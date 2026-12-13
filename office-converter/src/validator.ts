import path from "node:path";
import zlib from "node:zlib";

export type SupportedOfficeExtension =
  | "doc"
  | "docx"
  | "xls"
  | "xlsx"
  | "ppt"
  | "pptx";

export const SUPPORTED_OFFICE_EXTENSIONS: ReadonlySet<SupportedOfficeExtension> =
  new Set(["doc", "docx", "xls", "xlsx", "ppt", "pptx"]);

export class WorkerValidationError extends Error {
  public readonly statusCode: number;
  public readonly code: string;
  public readonly retryable: boolean;

  constructor(
    statusCode: number,
    code: string,
    message: string,
    retryable = false
  ) {
    super(message);
    this.name = "WorkerValidationError";
    this.statusCode = statusCode;
    this.code = code;
    this.retryable = retryable;
  }
}

export interface ValidationLimits {
  maxFileSizeBytes: number;
  maxUnpackedSizeBytes: number;
  maxCompressionRatio: number;
  maxZipEntries: number;
}

export interface ValidatedOfficePayload {
  extension: SupportedOfficeExtension;
  containerType: "ooxml" | "ole2";
  entryCount: number;
  totalUncompressedBytes: number;
}

const OLE2_MAGIC = Buffer.from([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]);
const ZIP_MAGIC = Buffer.from([0x50, 0x4b, 0x03, 0x04]);
const ZIP_EMPTY_MAGIC = Buffer.from([0x50, 0x4b, 0x05, 0x06]);
const EOCD_SIG = 0x06054b50;
const CEN_SIG = 0x02014b50;

const EXPECTED_OOXML_PREFIX: Record<"docx" | "xlsx" | "pptx", string> = {
  docx: "word/",
  xlsx: "xl/",
  pptx: "ppt/",
};

const CRITICAL_XML_INSPECT_NAMES = new Set([
  "[Content_Types].xml",
  "word/document.xml",
  "xl/workbook.xml",
  "ppt/presentation.xml",
]);

/**
 * Extracts and validates a supported Office file extension cleanly from a filename.
 */
export function normalizeOfficeExtension(
  rawFileName: string
): SupportedOfficeExtension {
  const base = path.basename((rawFileName || "").trim());
  const rawExt = path.extname(base).replace(/^\./, "").toLowerCase();
  if (
    SUPPORTED_OFFICE_EXTENSIONS.has(rawExt as SupportedOfficeExtension)
  ) {
    return rawExt as SupportedOfficeExtension;
  }
  throw new WorkerValidationError(
    400,
    "UnsupportedFormat",
    "Unsupported file format. Allowed formats: DOC, DOCX, XLS, XLSX, PPT, PPTX."
  );
}

function locateEocdOffset(buffer: Buffer): number {
  const minOffset = Math.max(0, buffer.length - 65_557);
  for (let i = buffer.length - 22; i >= minOffset; i--) {
    if (buffer.readUInt32LE(i) === EOCD_SIG) {
      return i;
    }
  }
  return -1;
}

function hasUtf16Marker(buffer: Buffer, asciiText: string): boolean {
  const utf16 = Buffer.from(asciiText, "utf16le");
  return buffer.includes(utf16) || buffer.includes(Buffer.from(asciiText, "ascii"));
}

/**
 * Inspects legacy OLE2 (.doc/.xls/.ppt) and encrypted OOXML wrappers for password protection.
 */
function inspectOle2Security(
  buffer: Buffer,
  extension: SupportedOfficeExtension
): void {
  if (buffer.length < 512 || !buffer.subarray(0, 8).equals(OLE2_MAGIC)) {
    throw new WorkerValidationError(
      422,
      "CorruptDocument",
      `Invalid binary ${extension.toUpperCase()} signature or truncated document header.`
    );
  }

  // Microsoft Office encrypts password-protected .docx/.xlsx/.pptx inside an
  // OLE2 Compound File containing `EncryptedPackage` & `EncryptionInfo`.
  if (
    (extension === "docx" || extension === "xlsx" || extension === "pptx") &&
    (hasUtf16Marker(buffer, "EncryptedPackage") ||
      hasUtf16Marker(buffer, "EncryptionInfo"))
  ) {
    throw new WorkerValidationError(
      422,
      "PasswordProtectedDocument",
      "Password-protected Office documents cannot be converted. Please remove the password and try again."
    );
  }

  // Note: Do not sample fixed sector offsets for legacy FIB flags because OLE2
  // directory/FAT sector ordering varies per file; rely on stream markers and
  // LibreOffice's authoritative decrypt check.

  // Legacy Excel (.xls) BIFF FILEPASS record (0x002F) near workbook stream start
  if (extension === "xls") {
    if (
      hasUtf16Marker(buffer, "EncryptedPackage") ||
      hasUtf16Marker(buffer, "EncryptionInfo")
    ) {
      throw new WorkerValidationError(
        422,
        "PasswordProtectedDocument",
        "Password-protected .xls workbooks cannot be converted. Please unlock the file first."
      );
    }
    const workbookStreamMarker = buffer.indexOf(
      Buffer.from("Workbook", "utf16le")
    );
    if (workbookStreamMarker === -1 && !hasUtf16Marker(buffer, "Book")) {
      // Allow Valid BIFF5/BIFF8 OLE2 variants, fail only obvious wrong-type OLE2 containers
      if (hasUtf16Marker(buffer, "WordDocument")) {
        throw new WorkerValidationError(
          422,
          "CorruptDocument",
          "File extension .xls does not match the internal Word document container."
        );
      }
    }
  }

  // Legacy PowerPoint (.ppt) encryption stream check
  if (
    extension === "ppt" &&
    (hasUtf16Marker(buffer, "EncryptedPackage") ||
      hasUtf16Marker(buffer, "CryptSession10Container"))
  ) {
    throw new WorkerValidationError(
      422,
      "PasswordProtectedDocument",
      "Password-protected .ppt presentations cannot be converted. Please unlock the file first."
    );
  }
}

/**
 * Inspects compressed OOXML (.docx/.xlsx/.pptx) archives from their Central
 * Directory before extraction to neutralize ZIP bombs, path traversal, XXE,
 * and encrypted containers cleanly.
 */
function inspectOoxmlZip(
  buffer: Buffer,
  extension: "docx" | "xlsx" | "pptx",
  limits: ValidationLimits
): { entryCount: number; totalUncompressedBytes: number } {
  const eocdOffset = locateEocdOffset(buffer);
  if (eocdOffset === -1) {
    throw new WorkerValidationError(
      422,
      "CorruptDocument",
      `Corrupt ${extension.toUpperCase()} archive: missing ZIP end-of-central-directory record.`
    );
  }

  const totalEntries = buffer.readUInt16LE(eocdOffset + 10);
  const centralDirSize = buffer.readUInt32LE(eocdOffset + 12);
  const centralDirOffset = buffer.readUInt32LE(eocdOffset + 16);

  if (
    totalEntries === 0xffff ||
    centralDirOffset === 0xffffffff ||
    centralDirSize === 0xffffffff
  ) {
    throw new WorkerValidationError(
      422,
      "ZipBombDetected",
      "Zip64 oversized Office archives are rejected to protect worker memory."
    );
  }

  if (totalEntries === 0) {
    throw new WorkerValidationError(
      422,
      "CorruptDocument",
      "Office archive contains zero entries."
    );
  }

  if (totalEntries > limits.maxZipEntries) {
    throw new WorkerValidationError(
      422,
      "ZipBombDetected",
      `Archive contains too many entries (${totalEntries} > ${limits.maxZipEntries}).`
    );
  }

  if (
    centralDirOffset + centralDirSize > eocdOffset ||
    centralDirOffset < 0
  ) {
    throw new WorkerValidationError(
      422,
      "CorruptDocument",
      "Corrupt Office archive: invalid central directory boundaries."
    );
  }

  let cursor = centralDirOffset;
  let parsedEntries = 0;
  let totalUncompressed = 0;
  let hasContentTypes = false;
  let hasExpectedPrefix = false;
  const expectedPrefix = EXPECTED_OOXML_PREFIX[extension];
  const criticalEntries: Array<{
    name: string;
    method: number;
    compressedSize: number;
    uncompressedSize: number;
    localHeaderOffset: number;
  }> = [];

  while (cursor < centralDirOffset + centralDirSize && parsedEntries < totalEntries) {
    if (cursor + 46 > buffer.length || buffer.readUInt32LE(cursor) !== CEN_SIG) {
      throw new WorkerValidationError(
        422,
        "CorruptDocument",
        "Corrupt Office archive: invalid central directory entry."
      );
    }

    const gpFlag = buffer.readUInt16LE(cursor + 8);
    const compressionMethod = buffer.readUInt16LE(cursor + 10);
    const compressedSize = buffer.readUInt32LE(cursor + 20);
    const uncompressedSize = buffer.readUInt32LE(cursor + 24);
    const fileNameLen = buffer.readUInt16LE(cursor + 28);
    const extraLen = buffer.readUInt16LE(cursor + 30);
    const commentLen = buffer.readUInt16LE(cursor + 32);
    const localHeaderOffset = buffer.readUInt32LE(cursor + 42);

    const nameStart = cursor + 46;
    const nameEnd = nameStart + fileNameLen;
    if (nameEnd > centralDirOffset + centralDirSize) {
      throw new WorkerValidationError(
        422,
        "CorruptDocument",
        "Corrupt Office archive: truncated entry name."
      );
    }

    // Encrypted entry bit (bit 0)
    if ((gpFlag & 0x0001) !== 0) {
      throw new WorkerValidationError(
        422,
        "PasswordProtectedDocument",
        "Password-protected Office documents cannot be converted."
      );
    }

    const entryName = buffer.subarray(nameStart, nameEnd).toString("utf8");
    if (
      entryName.includes("\0") ||
      entryName.startsWith("/") ||
      entryName.startsWith("\\") ||
      /(^|[\\/])\.\.([\\/]|$)/.test(entryName)
    ) {
      throw new WorkerValidationError(
        422,
        "UnsafeDocumentContent",
        "Archive contains unsafe path traversal entry names."
      );
    }

    if (
      compressedSize === 0xffffffff ||
      uncompressedSize === 0xffffffff
    ) {
      throw new WorkerValidationError(
        422,
        "ZipBombDetected",
        "Zip64 oversized entry detected and rejected."
      );
    }

    totalUncompressed += uncompressedSize;
    if (totalUncompressed > limits.maxUnpackedSizeBytes) {
      throw new WorkerValidationError(
        422,
        "ZipBombDetected",
        `Unpacked archive size exceeds safety limit (${Math.round(
          limits.maxUnpackedSizeBytes / (1024 * 1024)
        )} MB).`
      );
    }

    if (entryName === "[Content_Types].xml") {
      hasContentTypes = true;
    }
    if (entryName.startsWith(expectedPrefix)) {
      hasExpectedPrefix = true;
    }

    if (CRITICAL_XML_INSPECT_NAMES.has(entryName)) {
      criticalEntries.push({
        name: entryName,
        method: compressionMethod,
        compressedSize,
        uncompressedSize,
        localHeaderOffset,
      });
    }

    parsedEntries++;
    cursor = nameEnd + extraLen + commentLen;
  }

  // Enforce compression ratio guard once unpacked content exceeds 1 MB
  const compressionRatio =
    buffer.length > 0 ? totalUncompressed / buffer.length : 0;
  if (
    totalUncompressed > 1_048_576 &&
    compressionRatio > limits.maxCompressionRatio
  ) {
    throw new WorkerValidationError(
      422,
      "ZipBombDetected",
      `Suspicious archive compression ratio (${compressionRatio.toFixed(
        1
      )}:1 exceeds ${limits.maxCompressionRatio}:1 limit).`
    );
  }

  if (!hasContentTypes || !hasExpectedPrefix) {
    throw new WorkerValidationError(
      422,
      "CorruptDocument",
      `Archive is missing required ${extension.toUpperCase()} document structure.`
    );
  }

  // Bounded XXE inspection on root OOXML manifests
  for (const item of criticalEntries) {
    const lfh = item.localHeaderOffset;
    if (lfh + 30 > buffer.length || buffer.readUInt32LE(lfh) !== 0x04034b50) {
      throw new WorkerValidationError(
        422,
        "CorruptDocument",
        `Corrupt local file header for ${item.name}.`
      );
    }
    const lfhNameLen = buffer.readUInt16LE(lfh + 26);
    const lfhExtraLen = buffer.readUInt16LE(lfh + 28);
    const dataStart = lfh + 30 + lfhNameLen + lfhExtraLen;
    const dataEnd = dataStart + item.compressedSize;
    if (item.compressedSize === 0 || dataEnd > buffer.length) continue;

    // Cap single root XML inspect at 4 MB unpacked
    const maxXmlInspect = Math.min(item.uncompressedSize || 4_194_304, 4_194_304);
    const rawSlice = buffer.subarray(dataStart, dataEnd);
    let xmlBytes: Buffer;
    try {
      if (item.method === 0) {
        xmlBytes = rawSlice.subarray(0, maxXmlInspect);
      } else if (item.method === 8) {
        xmlBytes = zlib.inflateRawSync(rawSlice, {
          maxOutputLength: maxXmlInspect,
        });
      } else {
        continue;
      }
    } catch {
      throw new WorkerValidationError(
        422,
        "CorruptDocument",
        `Failed to read ${item.name} from Office archive.`
      );
    }

    const headText = xmlBytes.subarray(0, 8192).toString("utf8");
    if (/<!\s*(DOCTYPE|ENTITY)\b/i.test(headText)) {
      throw new WorkerValidationError(
        422,
        "UnsafeDocumentContent",
        `Disallowed XML DTD/ENTITY declaration detected in ${item.name}.`
      );
    }
  }

  return {
    entryCount: parsedEntries,
    totalUncompressedBytes: totalUncompressed,
  };
}

/**
 * Validates uploaded Office document buffer against extension, file size,
 * archive integrity, encryption, ZIP bombs, and XXE threats.
 */
export function validateOfficeBuffer(
  buffer: Buffer,
  originalFileName: string,
  limits: ValidationLimits
): ValidatedOfficePayload {
  const extension = normalizeOfficeExtension(originalFileName);

  if (!buffer || buffer.length === 0) {
    throw new WorkerValidationError(
      400,
      "EmptyDocument",
      "Uploaded Office document is empty."
    );
  }

  if (buffer.length > limits.maxFileSizeBytes) {
    throw new WorkerValidationError(
      413,
      "PayloadTooLarge",
      `Document exceeds maximum allowed size (${Math.round(
        limits.maxFileSizeBytes / (1024 * 1024)
      )} MB).`
    );
  }

  // Password-protected OOXML files use an OLE2 container instead of PKZIP.
  if (buffer.length >= 8 && buffer.subarray(0, 8).equals(OLE2_MAGIC)) {
    inspectOle2Security(buffer, extension);
    return {
      extension,
      containerType: "ole2",
      entryCount: 1,
      totalUncompressedBytes: buffer.length,
    };
  }

  if (extension === "doc" || extension === "xls" || extension === "ppt") {
    // Reject non-OLE2 content masquerading as legacy Office binaries
    throw new WorkerValidationError(
      422,
      "CorruptDocument",
      `Invalid binary ${extension.toUpperCase()} document header.`
    );
  }

  const isZipStart =
    buffer.length >= 4 &&
    (buffer.subarray(0, 4).equals(ZIP_MAGIC) ||
      buffer.subarray(0, 4).equals(ZIP_EMPTY_MAGIC));

  if (!isZipStart) {
    throw new WorkerValidationError(
      422,
      "CorruptDocument",
      `Invalid ${extension.toUpperCase()} archive signature.`
    );
  }

  const ooxmlSummary = inspectOoxmlZip(buffer, extension, limits);
  return {
    extension,
    containerType: "ooxml",
    entryCount: ooxmlSummary.entryCount,
    totalUncompressedBytes: ooxmlSummary.totalUncompressedBytes,
  };
}

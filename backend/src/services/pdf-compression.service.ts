import { PDFDocument, PDFName, PDFNumber, PDFRawStream } from "pdf-lib";
import sharp from "sharp";
import zlib from "zlib";
import { AppError } from "../errors/app-error";

export type CompressionLevel = "lossless" | "low" | "balanced" | "medium" | "high" | "extreme";

export interface CompressionProfileOptions {
  level: CompressionLevel;
  targetDpi: number;
  jpegQuality: number;
  allowGrayscaleConversion: boolean;
  stripMetadata: boolean;
}

export interface CompressionResult {
  compressedBuffer: Buffer;
  originalSizeBytes: number;
  compressedSizeBytes: number;
  reductionPercentage: number;
  level: string;
  isReduced: boolean;
  documentType: "text_only" | "scanned" | "photo_heavy" | "mixed";
  imagesOptimizedCount: number;
  totalImagesCount: number;
  validationPassed: boolean;
  diagnostics: string[];
}

export class PdfCompressionService {
  /**
   * Resolves compression parameters from level profile
   */
  public static getProfile(level: CompressionLevel = "balanced"): CompressionProfileOptions {
    const normalized = (level || "balanced").toLowerCase() as CompressionLevel;
    switch (normalized) {
      case "lossless":
        return {
          level: "lossless",
          targetDpi: 300,
          jpegQuality: 92,
          allowGrayscaleConversion: false,
          stripMetadata: false,
        };
      case "low":
        return {
          level: "low",
          targetDpi: 200,
          jpegQuality: 85,
          allowGrayscaleConversion: false,
          stripMetadata: true,
        };
      case "high":
        return {
          level: "high",
          targetDpi: 120,
          jpegQuality: 60,
          allowGrayscaleConversion: true,
          stripMetadata: true,
        };
      case "extreme":
        return {
          level: "extreme",
          targetDpi: 96,
          jpegQuality: 45,
          allowGrayscaleConversion: true,
          stripMetadata: true,
        };
      case "balanced":
      case "medium":
      default:
        return {
          level: "balanced",
          targetDpi: 150,
          jpegQuality: 75,
          allowGrayscaleConversion: true,
          stripMetadata: true,
        };
    }
  }

  /**
   * Content-aware adaptive PDF compression.
   * Optimizes images, deflates syntax streams, and packages object streams.
   * Never overwrites original or increases file size.
   */
  public static async compressPdf(
    buffer: Buffer,
    level: CompressionLevel = "balanced"
  ): Promise<CompressionResult> {
    if (!buffer || buffer.length === 0) {
      throw new AppError(400, "BadRequest", "PDF buffer is empty or missing.");
    }

    const originalSizeBytes = buffer.length;
    const profile = this.getProfile(level);
    const diagnostics: string[] = [];

    let pdfDoc: PDFDocument;
    try {
      pdfDoc = await PDFDocument.load(buffer, { ignoreEncryption: false });
    } catch (err: any) {
      throw new AppError(400, "BadRequest", `Cannot load PDF document: ${err.message}`);
    }

    const pageCount = pdfDoc.getPageCount();
    diagnostics.push(`Loaded PDF with ${pageCount} page(s). Original size: ${(originalSizeBytes / 1024).toFixed(1)} KB.`);

    // 1. Audit Indirect Objects for Image XObjects
    const indirectObjects = pdfDoc.context.enumerateIndirectObjects();
    const imageObjects: Array<{ ref: any; obj: PDFRawStream }> = [];

    for (const [ref, obj] of indirectObjects) {
      if (obj instanceof PDFRawStream) {
        const dict = obj.dict;
        const subtype = dict.get(PDFName.of("Subtype"));
        if (subtype && subtype.toString() === "/Image") {
          imageObjects.push({ ref, obj });
        }
      }
    }

    const totalImagesCount = imageObjects.length;
    let documentType: "text_only" | "scanned" | "photo_heavy" | "mixed" = "text_only";

    if (totalImagesCount === 0) {
      documentType = "text_only";
      diagnostics.push("Document classified as TEXT_ONLY (0 embedded image XObjects). Prioritizing lossless optimization.");
    } else if (totalImagesCount === pageCount) {
      documentType = "scanned";
      diagnostics.push(`Document classified as SCANNED (${totalImagesCount} page-matched images). Applying adaptive scan optimization.`);
    } else if (totalImagesCount > pageCount * 1.5) {
      documentType = "photo_heavy";
      diagnostics.push(`Document classified as PHOTO_HEAVY (${totalImagesCount} images across ${pageCount} pages).`);
    } else {
      documentType = "mixed";
      diagnostics.push(`Document classified as MIXED (Vector text with ${totalImagesCount} image resources).`);
    }

    let imagesOptimizedCount = 0;

    // 2. Adaptive Image Optimization (Only for eligible non-lossless profiles)
    if (profile.level !== "lossless" && totalImagesCount > 0) {
      for (let i = 0; i < imageObjects.length; i++) {
        const { obj } = imageObjects[i];
        const dict = obj.dict;
        const filterName = dict.get(PDFName.of("Filter"))?.toString();
        const origWidth = dict.get(PDFName.of("Width"));
        const origHeight = dict.get(PDFName.of("Height"));
        const widthVal = origWidth instanceof PDFNumber ? origWidth.asNumber() : null;
        const heightVal = origHeight instanceof PDFNumber ? origHeight.asNumber() : null;

        const originalStreamLength = obj.contents.length;
        let optimizedStream: Buffer | null = null;
        let newWidth = widthVal;
        let newHeight = heightVal;
        let newFilter = filterName;

        try {
          if (filterName === "/DCTDecode") {
            // JPEG Stream
            const rawJpeg = Buffer.from(obj.contents);
            const meta = await sharp(rawJpeg).metadata();
            const currentWidth = meta.width || widthVal || 1000;
            const currentHeight = meta.height || heightVal || 1000;

            // Downsample if dimensions exceed target resolution (assuming ~8.5x11 inch page)
            const maxDimensionAllowed = Math.round((profile.targetDpi * 11.0));
            const shouldResize = currentWidth > maxDimensionAllowed || currentHeight > maxDimensionAllowed;
            const scaleFactor = shouldResize
              ? Math.min(maxDimensionAllowed / currentWidth, maxDimensionAllowed / currentHeight)
              : 1.0;

            newWidth = Math.round(currentWidth * scaleFactor);
            newHeight = Math.round(currentHeight * scaleFactor);

            let sharpPipeline = sharp(rawJpeg);
            if (shouldResize && scaleFactor < 1.0) {
              sharpPipeline = sharpPipeline.resize({
                width: newWidth,
                height: newHeight,
                fit: "inside",
                kernel: "lanczos3",
              });
            }

            const candidateJpeg = await sharpPipeline
              .jpeg({
                quality: profile.jpegQuality,
                progressive: true,
                mozjpeg: true,
              })
              .toBuffer();

            // Strict rule: Only keep candidate if strictly smaller than original stream
            if (candidateJpeg.length < originalStreamLength) {
              optimizedStream = candidateJpeg;
              newFilter = "/DCTDecode";
            }
          } else if (filterName === "/FlateDecode" && widthVal && heightVal) {
            // Flate-decoded raster bitmap
            let inflated: Buffer;
            try {
              inflated = zlib.inflateSync(Buffer.from(obj.contents));
            } catch {
              continue; // Cannot safely inflate, retain original
            }

            // Detect channels from byte length
            const pixelCount = widthVal * heightVal;
            const channels = Math.round(inflated.length / pixelCount);

            if (channels === 3 || channels === 4 || channels === 1) {
              const maxDim = Math.round(profile.targetDpi * 11.0);
              const shouldResize = widthVal > maxDim || heightVal > maxDim;
              const scale = shouldResize ? Math.min(maxDim / widthVal, maxDim / heightVal) : 1.0;
              newWidth = Math.round(widthVal * scale);
              newHeight = Math.round(heightVal * scale);

              // Candidate 1: Grayscale Deflated Raw
              let candidate1: Buffer | null = null;
              if (profile.allowGrayscaleConversion) {
                try {
                  const grayRaw = await sharp(inflated, { raw: { width: widthVal, height: heightVal, channels: channels as 1 | 3 | 4 } })
                    .resize({ width: newWidth, height: newHeight, fit: "inside" })
                    .grayscale()
                    .raw()
                    .toBuffer();
                  candidate1 = zlib.deflateSync(grayRaw, { level: 9 });
                } catch {}
              }

              // Candidate 2: High-Quality JPEG
              let candidate2: Buffer | null = null;
              try {
                candidate2 = await sharp(inflated, { raw: { width: widthVal, height: heightVal, channels: channels as 1 | 3 | 4 } })
                  .resize({ width: newWidth, height: newHeight, fit: "inside" })
                  .jpeg({ quality: profile.jpegQuality, mozjpeg: true })
                  .toBuffer();
              } catch {}

              // Choose the smallest candidate that beats original stream
              if (candidate1 && candidate1.length < originalStreamLength) {
                optimizedStream = candidate1;
                newFilter = "/FlateDecode";
                dict.set(PDFName.of("ColorSpace"), PDFName.of("DeviceGray"));
                dict.set(PDFName.of("BitsPerComponent"), PDFNumber.of(8));
              }

              if (candidate2 && candidate2.length < (optimizedStream ? optimizedStream.length : originalStreamLength)) {
                optimizedStream = candidate2;
                newFilter = "/DCTDecode";
                dict.set(PDFName.of("ColorSpace"), PDFName.of("DeviceRGB"));
                dict.set(PDFName.of("BitsPerComponent"), PDFNumber.of(8));
              }
            }
          }

          // Apply replacement if optimization succeeded
          if (optimizedStream && optimizedStream.length < originalStreamLength) {
            (obj as any).contents = new Uint8Array(optimizedStream);
            dict.set(PDFName.of("Length"), PDFNumber.of(optimizedStream.length));
            if (newFilter) {
              dict.set(PDFName.of("Filter"), PDFName.of(newFilter.replace("/", "")));
            }
            if (newWidth) dict.set(PDFName.of("Width"), PDFNumber.of(newWidth));
            if (newHeight) dict.set(PDFName.of("Height"), PDFNumber.of(newHeight));

            imagesOptimizedCount++;
          }
        } catch (err: any) {
          diagnostics.push(`Warning: skipping image object ${i + 1}: ${err.message}`);
        }
      }
    }

    // 3. Serialize with Object Streams and Deflated Streams
    const savedBytes = await pdfDoc.save({
      useObjectStreams: true,
      addDefaultPage: false,
    });

    let compressedBuffer = Buffer.from(savedBytes.buffer, savedBytes.byteOffset, savedBytes.byteLength);
    let compressedSizeBytes = compressedBuffer.length;

    // 4. Output Validation: Reopen document to verify structural integrity
    let validationPassed = false;
    try {
      const verifyDoc = await PDFDocument.load(compressedBuffer);
      if (verifyDoc.getPageCount() === pageCount) {
        validationPassed = true;
        diagnostics.push("Output validation passed: Successfully reopened and confirmed page count matches.");
      } else {
        throw new Error(`Page count mismatch: expected ${pageCount}, got ${verifyDoc.getPageCount()}`);
      }
    } catch (valErr: any) {
      diagnostics.push(`Validation failure: ${valErr.message}. Reverting to original bytes.`);
      compressedBuffer = Buffer.from(buffer);
      compressedSizeBytes = originalSizeBytes;
      validationPassed = false;
    }

    // 5. Compare sizes and enforce non-expansion rule
    let isReduced = false;
    let reductionPercentage = 0;

    if (validationPassed && compressedSizeBytes < originalSizeBytes) {
      reductionPercentage = parseFloat(
        (((originalSizeBytes - compressedSizeBytes) / originalSizeBytes) * 100).toFixed(2)
      );
      isReduced = true;
      diagnostics.push(`Successfully reduced file size by ${reductionPercentage}% (${(originalSizeBytes / 1024).toFixed(1)} KB -> ${(compressedSizeBytes / 1024).toFixed(1)} KB).`);
    } else {
      // Document was already maximally compressed or grew slightly due to headers
      compressedBuffer = Buffer.from(buffer);
      compressedSizeBytes = originalSizeBytes;
      reductionPercentage = 0;
      isReduced = false;
      diagnostics.push("Document is already maximally compressed or lossless serialization did not yield smaller size. Original bytes safely preserved.");
    }

    return {
      compressedBuffer,
      originalSizeBytes,
      compressedSizeBytes,
      reductionPercentage,
      level: profile.level,
      isReduced,
      documentType,
      imagesOptimizedCount,
      totalImagesCount,
      validationPassed,
      diagnostics,
    };
  }
}

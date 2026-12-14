import crypto from "crypto";
import fs from "fs";
import path from "path";
import { env } from "../config/environment";
import { AppError } from "../errors/app-error";

export type OfficeDocumentType = "word" | "spreadsheet" | "presentation";

export interface WopiSession {
  sessionId: string;
  userId: string;
  userName: string;
  baseFileName: string;
  extension: string;
  documentType: OfficeDocumentType;
  mimeType: string;
  filePath: string;
  sizeBytes: number;
  version: number;
  lockId: string | null;
  lockExpiresAt: number | null;
  revoked: boolean;
  createdAt: number;
  expiresAt: number;
  maxExpiresAt: number;
}

export const SESSION_TTL_MS = 15 * 60 * 1000; // 15 minutes idle window
export const MAX_SESSION_LIFETIME_MS = 4 * 60 * 60 * 1000; // 4 hours hard ceiling
export const LOCK_TTL_MS = 30 * 60 * 1000; // 30 minutes WOPI lock TTL

export const OFFICE_EXTENSIONS = new Set([
  ".doc",
  ".docx",
  ".xls",
  ".xlsx",
  ".ppt",
  ".pptx",
]);

const MIME_BY_EXTENSION: Record<string, string> = {
  ".doc": "application/msword",
  ".docx":
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  ".xls": "application/vnd.ms-excel",
  ".xlsx":
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  ".ppt": "application/vnd.ms-powerpoint",
  ".pptx":
    "application/vnd.openxmlformats-officedocument.presentationml.presentation",
};

const TYPE_BY_EXTENSION: Record<string, OfficeDocumentType> = {
  ".doc": "word",
  ".docx": "word",
  ".xls": "spreadsheet",
  ".xlsx": "spreadsheet",
  ".ppt": "presentation",
  ".pptx": "presentation",
};

function getWopiSessionRoot(): string {
  const dir = path.resolve(env.STORAGE_LOCAL_PATH, "wopi_sessions");
  if (!fs.existsSync(dir)) {
    fs.mkdirSync(dir, { recursive: true });
  }
  return dir;
}

function sanitizeBaseName(raw: string): string {
  const base = path
    .basename(raw || "")
    .replace(/[\x00-\x1F\x7F\\/:\*\?"<>\|]/g, "_")
    .trim();
  return base.length > 0 ? base : "Document";
}

function hasDisallowedBinaryHeader(ext: string, buffer: Buffer): boolean {
  // Reject DOS/PE executables masquerading as Office documents
  if (buffer.length >= 2 && buffer[0] === 0x4d && buffer[1] === 0x5a) {
    return true;
  }
  // Reject PDFs masquerading as Office extensions
  if (
    buffer.length >= 5 &&
    buffer[0] === 0x25 &&
    buffer[1] === 0x50 &&
    buffer[2] === 0x44 &&
    buffer[3] === 0x46 &&
    buffer[4] === 0x2d
  ) {
    return true;
  }
  // Modern OpenXML (.docx/.xlsx/.pptx) must start with ZIP (PK) or OLE2 (encrypted OOXML)
  if (ext === ".docx" || ext === ".xlsx" || ext === ".pptx") {
    const isZip = buffer.length >= 4 && buffer[0] === 0x50 && buffer[1] === 0x4b;
    const isOle2 =
      buffer.length >= 4 &&
      buffer[0] === 0xd0 &&
      buffer[1] === 0xcf &&
      buffer[2] === 0x11 &&
      buffer[3] === 0xe0;
    return !isZip && !isOle2;
  }
  return false;
}

export class WopiService {
  private static sessions = new Map<string, WopiSession>();
  private static revokedSessionIds = new Map<string, number>();

  static getMimeTypeForExtension(ext: string): string {
    return (
      MIME_BY_EXTENSION[ext.toLowerCase()] || "application/octet-stream"
    );
  }

  static getDocumentTypeForExtension(ext: string): OfficeDocumentType {
    return TYPE_BY_EXTENSION[ext.toLowerCase()] || "word";
  }

  private static isLoopbackUrl(rawUrl: string): boolean {
    try {
      const host = new URL(rawUrl).hostname.toLowerCase();
      return host === "localhost" || host === "127.0.0.1" || host === "::1";
    } catch {
      return false;
    }
  }

  static getCollaboraBaseUrl(): string {
    const raw =
      process.env.COLLABORA_CODE_URL ||
      process.env.COLLABORA_BASE_URL ||
      env.COLLABORA_CODE_URL ||
      "";
    const trimmed = raw.trim().replace(/\/+$/, "");
    if (trimmed.length > 0) {
      if (env.NODE_ENV === "production" && this.isLoopbackUrl(trimmed)) {
        throw new AppError(
          503,
          "ServiceUnavailable",
          "Collabora CODE production URL cannot point to localhost or 127.0.0.1."
        );
      }
      return trimmed;
    }
    if (env.NODE_ENV === "production") {
      throw new AppError(
        503,
        "ServiceUnavailable",
        "Collabora CODE server is not configured (COLLABORA_CODE_URL is missing)."
      );
    }
    return "http://127.0.0.1:9980";
  }

  static getBackendPublicBaseUrl(fallbackHost?: string): string {
    const configured =
      process.env.WOPI_BACKEND_URL ||
      process.env.WOPI_BASE_URL ||
      env.WOPI_BACKEND_URL ||
      "";
    if (configured.trim().length > 0) {
      const trimmed = configured.trim().replace(/\/+$/, "");
      if (env.NODE_ENV === "production" && this.isLoopbackUrl(trimmed)) {
        throw new AppError(
          503,
          "ServiceUnavailable",
          "WOPI_BACKEND_URL cannot point to localhost or 127.0.0.1 in production."
        );
      }
      return trimmed;
    }
    if (fallbackHost) {
      return fallbackHost.replace(/\/+$/, "");
    }
    return `http://127.0.0.1:${env.PORT}`;
  }

  static createSession(params: {
    userId: string;
    userName: string;
    originalName: string;
    fileBuffer: Buffer;
    sessionTtlMs?: number;
    maxLifetimeMs?: number;
    tokenTtlMs?: number;
  }): {
    session: WopiSession;
    accessToken: string;
    accessTokenTtl: number;
  } {
    this.pruneExpiredSessions();

    const safeName = sanitizeBaseName(params.originalName);
    const ext = path.extname(safeName).toLowerCase();
    if (!OFFICE_EXTENSIONS.has(ext)) {
      throw new AppError(
        400,
        "UnsupportedFormat",
        `Unsupported Office format "${ext || "unknown"}". Supported formats: .doc, .docx, .xls, .xlsx, .ppt, .pptx.`
      );
    }

    if (!params.fileBuffer || params.fileBuffer.length === 0) {
      throw new AppError(400, "EmptyFile", "Cannot edit an empty document.");
    }

    if (params.fileBuffer.length > env.MAX_FILE_SIZE_BYTES) {
      throw new AppError(
        413,
        "FileTooLarge",
        "Document exceeds maximum allowed size of 25 MB."
      );
    }

    if (hasDisallowedBinaryHeader(ext, params.fileBuffer)) {
      throw new AppError(
        400,
        "InvalidFileSignature",
        `File content does not match expected ${ext.toUpperCase()} document signature.`
      );
    }

    const sessionId = crypto.randomUUID();
    const root = getWopiSessionRoot();
    const targetPath = path.join(root, `${sessionId}${ext}`);
    const tmpPath = `${targetPath}.tmp`;

    fs.writeFileSync(tmpPath, params.fileBuffer);
    fs.renameSync(tmpPath, targetPath);

    const now = Date.now();
    const maxLife = Math.min(
      Math.max(100, params.maxLifetimeMs ?? MAX_SESSION_LIFETIME_MS),
      MAX_SESSION_LIFETIME_MS
    );
    const idleTtl = Math.min(
      Math.max(50, params.sessionTtlMs ?? SESSION_TTL_MS),
      maxLife
    );

    const maxExpiresAt = now + maxLife;
    const expiresAt = Math.min(now + idleTtl, maxExpiresAt);

    const session: WopiSession = {
      sessionId,
      userId: params.userId,
      userName: params.userName || "Vertex Docs User",
      baseFileName: safeName,
      extension: ext,
      documentType: this.getDocumentTypeForExtension(ext),
      mimeType: this.getMimeTypeForExtension(ext),
      filePath: targetPath,
      sizeBytes: params.fileBuffer.length,
      version: 1,
      lockId: null,
      lockExpiresAt: null,
      revoked: false,
      createdAt: now,
      expiresAt,
      maxExpiresAt,
    };

    this.sessions.set(sessionId, session);
    const tokenExp =
      params.tokenTtlMs !== undefined
        ? now + Math.max(1, params.tokenTtlMs)
        : session.maxExpiresAt;
    const accessToken = this.signWopiToken(
      sessionId,
      params.userId,
      tokenExp
    );
    return {
      session,
      accessToken,
      accessTokenTtl: tokenExp,
    };
  }

  static signWopiToken(
    sessionId: string,
    userId: string,
    expiresAt: number
  ): string {
    const payload = Buffer.from(
      JSON.stringify({ sid: sessionId, uid: userId, exp: expiresAt })
    ).toString("base64url");
    const sig = crypto
      .createHmac("sha256", env.JWT_ACCESS_SECRET)
      .update(payload)
      .digest("base64url");
    return `${payload}.${sig}`;
  }

  static verifyWopiToken(
    token: string,
    expectedSessionId: string
  ): WopiSession {
    if (!token || !token.includes(".")) {
      throw new AppError(401, "Unauthorized", "Missing or malformed WOPI token.");
    }

    const [payloadB64, sigB64] = token.split(".", 2);
    if (!payloadB64 || !sigB64) {
      throw new AppError(401, "Unauthorized", "Invalid WOPI token format.");
    }

    const expectedSig = crypto
      .createHmac("sha256", env.JWT_ACCESS_SECRET)
      .update(payloadB64)
      .digest("base64url");

    const sigBuf = Buffer.from(sigB64);
    const expectedBuf = Buffer.from(expectedSig);
    if (
      sigBuf.length !== expectedBuf.length ||
      !crypto.timingSafeEqual(sigBuf, expectedBuf)
    ) {
      throw new AppError(401, "Unauthorized", "Invalid WOPI token signature.");
    }

    let decoded: { sid: string; uid: string; exp: number };
    try {
      decoded = JSON.parse(
        Buffer.from(payloadB64, "base64url").toString("utf8")
      );
    } catch {
      throw new AppError(401, "Unauthorized", "Invalid WOPI token payload.");
    }

    if (decoded.sid !== expectedSessionId) {
      throw new AppError(
        403,
        "Forbidden",
        "WOPI token does not match requested file."
      );
    }

    if (this.revokedSessionIds.has(expectedSessionId)) {
      throw new AppError(
        401,
        "Unauthorized",
        "WOPI editing session has been revoked."
      );
    }

    if (Date.now() > decoded.exp) {
      throw new AppError(401, "Unauthorized", "WOPI token has expired.");
    }

    const session = this.sessions.get(expectedSessionId);
    if (!session || session.revoked || Date.now() > session.expiresAt) {
      if (session) {
        this.cleanupSessionRecord(session.sessionId, session);
      }
      throw new AppError(
        404,
        "NotFound",
        "Editing session not found or expired."
      );
    }

    if (session.userId !== decoded.uid) {
      throw new AppError(403, "Forbidden", "Document ownership mismatch.");
    }

    return session;
  }

  static getOwnedSession(sessionId: string, userId: string): WopiSession {
    if (this.revokedSessionIds.has(sessionId)) {
      throw new AppError(
        410,
        "SessionRevoked",
        "Editing session has been revoked."
      );
    }

    const session = this.sessions.get(sessionId);
    if (!session || session.revoked || Date.now() > session.expiresAt) {
      if (session) {
        this.cleanupSessionRecord(session.sessionId, session);
      }
      throw new AppError(
        404,
        "NotFound",
        "Editing session not found or expired."
      );
    }
    if (session.userId !== userId) {
      throw new AppError(
        403,
        "Forbidden",
        "You do not own this editing session."
      );
    }
    return session;
  }

  /**
   * Renews an active, unrevoked session for long editing sessions, sliding the
   * idle expiration up to [session.maxExpiresAt] and returning a fresh HMAC token.
   */
  static renewSession(
    sessionId: string,
    userId: string,
    extendByMs: number = SESSION_TTL_MS
  ): {
    session: WopiSession;
    accessToken: string;
    accessTokenTtl: number;
  } {
    const session = this.getOwnedSession(sessionId, userId);
    const now = Date.now();
    if (now >= session.maxExpiresAt) {
      this.cleanupSessionRecord(sessionId, session);
      throw new AppError(
        401,
        "SessionExpired",
        "Maximum editing session lifetime reached. Please reopen the document."
      );
    }

    const boundedExtend = Math.min(Math.max(100, extendByMs), MAX_SESSION_LIFETIME_MS);
    session.expiresAt = Math.min(now + boundedExtend, session.maxExpiresAt);
    if (session.lockId && session.lockExpiresAt !== null) {
      session.lockExpiresAt = Math.max(session.lockExpiresAt, now + LOCK_TTL_MS);
    }

    const accessToken = this.signWopiToken(
      session.sessionId,
      session.userId,
      session.maxExpiresAt
    );

    return {
      session,
      accessToken,
      accessTokenTtl: session.maxExpiresAt,
    };
  }

  private static touchSessionActivity(session: WopiSession): void {
    const now = Date.now();
    if (now < session.maxExpiresAt && !session.revoked) {
      session.expiresAt = Math.min(now + SESSION_TTL_MS, session.maxExpiresAt);
    }
  }

  static getCheckFileInfo(session: WopiSession): Record<string, unknown> {
    if (session.revoked || Date.now() > session.expiresAt) {
      throw new AppError(
        404,
        "NotFound",
        "Editing session not found or expired."
      );
    }
    if (!fs.existsSync(session.filePath)) {
      throw new AppError(404, "NotFound", "Session document file is missing.");
    }
    const stat = fs.statSync(session.filePath);
    session.sizeBytes = stat.size;
    return {
      BaseFileName: session.baseFileName,
      FileExtension: session.extension,
      Size: stat.size,
      OwnerId: session.userId,
      UserId: session.userId,
      UserFriendlyName: session.userName,
      Version: String(session.version),
      UserCanWrite: true,
      SupportsUpdate: true,
      SupportsLocks: true,
      SupportsGetLock: true,
      SupportsExtendedLockLength: true,
      UserCanNotWriteRelative: true,
      DisableExport: false,
      DisablePrint: false,
      LastModifiedTime: new Date(stat.mtimeMs).toISOString(),
    };
  }

  static readFileBuffer(session: WopiSession): Buffer {
    if (session.revoked || Date.now() > session.expiresAt) {
      throw new AppError(
        404,
        "NotFound",
        "Editing session not found or expired."
      );
    }
    if (!fs.existsSync(session.filePath)) {
      throw new AppError(404, "NotFound", "Session document file is missing.");
    }
    return fs.readFileSync(session.filePath);
  }

  static writeFileBuffer(
    session: WopiSession,
    content: Buffer,
    requestLockId?: string
  ): { version: number; sizeBytes: number } {
    if (session.revoked || Date.now() > session.expiresAt) {
      throw new AppError(
        404,
        "NotFound",
        "Editing session not found or expired."
      );
    }

    if (!content || content.length === 0) {
      throw new AppError(
        400,
        "EmptyFile",
        "Cannot overwrite session document with empty content."
      );
    }

    if (content.length > env.MAX_FILE_SIZE_BYTES) {
      throw new AppError(
        413,
        "FileTooLarge",
        "Edited document exceeds maximum allowed size of 25 MB."
      );
    }

    this.clearExpiredLock(session);
    if (session.lockId && session.lockId !== (requestLockId || "")) {
      const err = new AppError(
        409,
        "LockMismatch",
        "Document is locked by another session."
      );
      (err as any).currentLock = session.lockId;
      throw err;
    }

    const tmpPath = `${session.filePath}.tmp`;
    fs.writeFileSync(tmpPath, content);
    fs.renameSync(tmpPath, session.filePath);
    session.sizeBytes = content.length;
    session.version += 1;
    this.touchSessionActivity(session);
    return { version: session.version, sizeBytes: session.sizeBytes };
  }

  static handleLockOperation(
    session: WopiSession,
    override: string,
    incomingLockId: string
  ): { status: number; currentLock?: string } {
    if (session.revoked || Date.now() > session.expiresAt) {
      return { status: 404 };
    }

    this.clearExpiredLock(session);
    const op = override.toUpperCase();

    if (op === "GET_LOCK") {
      return { status: 200, currentLock: session.lockId || "" };
    }

    if (!incomingLockId) {
      return { status: 400 };
    }

    if (op === "LOCK") {
      if (!session.lockId || session.lockId === incomingLockId) {
        session.lockId = incomingLockId;
        session.lockExpiresAt = Date.now() + LOCK_TTL_MS;
        this.touchSessionActivity(session);
        return { status: 200, currentLock: session.lockId };
      }
      return { status: 409, currentLock: session.lockId };
    }

    if (op === "REFRESH_LOCK") {
      if (session.lockId && session.lockId === incomingLockId) {
        session.lockExpiresAt = Date.now() + LOCK_TTL_MS;
        this.touchSessionActivity(session);
        return { status: 200, currentLock: session.lockId };
      }
      return { status: 409, currentLock: session.lockId || "" };
    }

    if (op === "UNLOCK") {
      if (session.lockId && session.lockId === incomingLockId) {
        session.lockId = null;
        session.lockExpiresAt = null;
        this.touchSessionActivity(session);
        return { status: 200, currentLock: "" };
      }
      return { status: 409, currentLock: session.lockId || "" };
    }

    return { status: 501 };
  }

  static deleteSession(sessionId: string, userId: string): void {
    const session = this.getOwnedSession(sessionId, userId);
    session.revoked = true;
    this.revokedSessionIds.set(sessionId, Date.now() + MAX_SESSION_LIFETIME_MS);
    this.cleanupSessionRecord(sessionId, session);
  }

  /**
   * Forces session expiration for deterministic security/expiration tests.
   */
  static expireSessionForTesting(sessionId: string): void {
    const session = this.sessions.get(sessionId);
    if (session) {
      session.expiresAt = Date.now() - 1000;
    }
  }

  private static cleanupSessionRecord(
    sessionId: string,
    session: WopiSession
  ): void {
    this.sessions.delete(sessionId);
    try {
      if (fs.existsSync(session.filePath)) {
        fs.unlinkSync(session.filePath);
      }
      const tmp = `${session.filePath}.tmp`;
      if (fs.existsSync(tmp)) {
        fs.unlinkSync(tmp);
      }
    } catch {
      // Best-effort cleanup
    }
  }

  private static clearExpiredLock(session: WopiSession): void {
    if (
      session.lockId &&
      session.lockExpiresAt !== null &&
      Date.now() > session.lockExpiresAt
    ) {
      session.lockId = null;
      session.lockExpiresAt = null;
    }
  }

  private static pruneExpiredSessions(): void {
    const now = Date.now();
    for (const [id, s] of this.sessions.entries()) {
      if (s.revoked || now > s.expiresAt) {
        this.cleanupSessionRecord(id, s);
      }
    }
    for (const [id, purgeAt] of this.revokedSessionIds.entries()) {
      if (now > purgeAt) {
        this.revokedSessionIds.delete(id);
      }
    }
    try {
      const root = getWopiSessionRoot();
      for (const entry of fs.readdirSync(root)) {
        const full = path.join(root, entry);
        const stat = fs.statSync(full);
        if (!stat.isFile()) continue;
        const stem = entry.replace(/\.tmp$/, "").replace(/\.[^.]+$/, "");
        if (
          !this.sessions.has(stem) &&
          now - stat.mtimeMs > MAX_SESSION_LIFETIME_MS
        ) {
          fs.unlinkSync(full);
        }
      }
    } catch {
      // Best-effort orphan cleanup
    }
  }
}

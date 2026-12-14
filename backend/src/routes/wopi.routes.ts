import { Router, Request, Response, NextFunction } from "express";
import express from "express";
import multer from "multer";
import { authenticateToken } from "../middlewares/auth.middleware";
import { env } from "../config/environment";
import { AppError } from "../errors/app-error";
import { DocumentService } from "../services/document.service";
import { WopiService } from "../services/wopi.service";

export const officeRouter = Router();
export const wopiRouter = Router();

const memoryUpload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: env.MAX_FILE_SIZE_BYTES },
});

function extractWopiToken(req: Request): string {
  const queryToken = req.query.access_token;
  if (typeof queryToken === "string" && queryToken.trim().length > 0) {
    return queryToken.trim();
  }
  const authHeader = req.headers.authorization;
  if (authHeader && authHeader.startsWith("Bearer ")) {
    return authHeader.substring(7).trim();
  }
  return "";
}

function buildEditorUrl(params: {
  backendBase: string;
  sessionId: string;
  accessToken: string;
  accessTokenTtl: number;
}): { wopiSrc: string; editorUrl: string } {
  const wopiSrc = `${params.backendBase}/wopi/files/${params.sessionId}`;
  const collaboraBase = WopiService.getCollaboraBaseUrl();
  const editorUrl = `${collaboraBase}/browser/dist/cool.html?WOPISrc=${encodeURIComponent(
    wopiSrc
  )}&access_token=${encodeURIComponent(
    params.accessToken
  )}&access_token_ttl=${params.accessTokenTtl}`;
  return { wopiSrc, editorUrl };
}

// ============================================================================
// Authenticated Office Session Endpoints (/api/office/*)
// ============================================================================
officeRouter.use(authenticateToken);

// POST /api/office/sessions - Create temporary WOPI editing session
// Supports Word (.doc/.docx), Excel (.xls/.xlsx), and PowerPoint (.ppt/.pptx)
officeRouter.post(
  "/sessions",
  memoryUpload.single("file"),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      let fileBuffer: Buffer;
      let originalName: string;

      if (req.file) {
        fileBuffer = req.file.buffer;
        originalName = req.file.originalname;
      } else if (
        typeof req.body?.documentId === "string" &&
        req.body.documentId.trim().length > 0
      ) {
        const doc = await DocumentService.getDocumentBuffer(
          req.body.documentId.trim(),
          req.user!.id
        );
        fileBuffer = doc.buffer;
        originalName = doc.originalName || doc.fileName;
      } else {
        throw new AppError(
          400,
          "BadRequest",
          "Document file or valid owned documentId is required."
        );
      }

      // Validate Collabora CODE availability before allocating session disk state
      WopiService.getCollaboraBaseUrl();

      const { session, accessToken, accessTokenTtl } = WopiService.createSession({
        userId: req.user!.id,
        userName: req.user!.email,
        originalName,
        fileBuffer,
      });

      const backendBase = WopiService.getBackendPublicBaseUrl(
        `${req.protocol}://${req.get("host")}`
      );
      const { wopiSrc, editorUrl } = buildEditorUrl({
        backendBase,
        sessionId: session.sessionId,
        accessToken,
        accessTokenTtl,
      });

      res.status(201).json({
        sessionId: session.sessionId,
        fileName: session.baseFileName,
        extension: session.extension,
        documentType: session.documentType,
        sizeBytes: session.sizeBytes,
        version: session.version,
        expiresAt: session.expiresAt,
        maxExpiresAt: session.maxExpiresAt,
        wopiSrc,
        accessToken,
        accessTokenTtl,
        editorUrl,
      });
    } catch (err) {
      next(err);
    }
  }
);

// POST /api/office/sessions/:sessionId/renew - Renew active session & rotate token
officeRouter.post(
  "/sessions/:sessionId/renew",
  (req: Request, res: Response, next: NextFunction) => {
    try {
      const { session, accessToken, accessTokenTtl } = WopiService.renewSession(
        String(req.params.sessionId),
        req.user!.id
      );
      const backendBase = WopiService.getBackendPublicBaseUrl(
        `${req.protocol}://${req.get("host")}`
      );
      const { wopiSrc, editorUrl } = buildEditorUrl({
        backendBase,
        sessionId: session.sessionId,
        accessToken,
        accessTokenTtl,
      });

      res.json({
        sessionId: session.sessionId,
        fileName: session.baseFileName,
        extension: session.extension,
        documentType: session.documentType,
        sizeBytes: session.sizeBytes,
        version: session.version,
        expiresAt: session.expiresAt,
        maxExpiresAt: session.maxExpiresAt,
        wopiSrc,
        accessToken,
        accessTokenTtl,
        editorUrl,
      });
    } catch (err) {
      next(err);
    }
  }
);

// GET /api/office/sessions/:sessionId/download - Download saved edited document
officeRouter.get(
  "/sessions/:sessionId/download",
  (req: Request, res: Response, next: NextFunction) => {
    try {
      const session = WopiService.getOwnedSession(
        String(req.params.sessionId),
        req.user!.id
      );
      const buffer = WopiService.readFileBuffer(session);
      res.setHeader(
        "Content-Disposition",
        `attachment; filename="${session.baseFileName}"`
      );
      res.setHeader("Cache-Control", "no-store");
      res.setHeader("X-Content-Type-Options", "nosniff");
      res.setHeader("X-Vertex-Document-Version", String(session.version));
      res.setHeader("X-Vertex-Document-Type", session.documentType);
      res.type(session.mimeType).send(buffer);
    } catch (err) {
      next(err);
    }
  }
);

// DELETE /api/office/sessions/:sessionId - Clean up & revoke editing session
officeRouter.delete(
  "/sessions/:sessionId",
  (req: Request, res: Response, next: NextFunction) => {
    try {
      WopiService.deleteSession(String(req.params.sessionId), req.user!.id);
      res.json({ deleted: true, revoked: true });
    } catch (err) {
      next(err);
    }
  }
);

// ============================================================================
// WOPI Host Endpoints (/wopi/files/*) called by Collabora CODE
// ============================================================================

// CheckFileInfo
wopiRouter.get(
  "/files/:fileId",
  (req: Request, res: Response, next: NextFunction) => {
    try {
      const fileId = String(req.params.fileId);
      const session = WopiService.verifyWopiToken(
        extractWopiToken(req),
        fileId
      );
      res.json(WopiService.getCheckFileInfo(session));
    } catch (err) {
      next(err);
    }
  }
);

// GetFile
wopiRouter.get(
  "/files/:fileId/contents",
  (req: Request, res: Response, next: NextFunction) => {
    try {
      const fileId = String(req.params.fileId);
      const session = WopiService.verifyWopiToken(
        extractWopiToken(req),
        fileId
      );
      const buffer = WopiService.readFileBuffer(session);
      res.type("application/octet-stream").send(buffer);
    } catch (err) {
      next(err);
    }
  }
);

// PutFile
wopiRouter.post(
  "/files/:fileId/contents",
  // Match all requests even when callers (such as WOPI clients or fetch(Buffer))
  // omit the Content-Type header; Express's default type-is check skips headerless bodies.
  express.raw({ type: () => true, limit: "26mb" }),
  (req: Request, res: Response, next: NextFunction) => {
    try {
      const fileId = String(req.params.fileId);
      const session = WopiService.verifyWopiToken(
        extractWopiToken(req),
        fileId
      );
      const bodyBuffer = Buffer.isBuffer(req.body)
        ? req.body
        : typeof req.body === "string"
        ? Buffer.from(req.body)
        : Buffer.alloc(0);
      const lockHeader = req.headers["x-wopi-lock"];
      const lockId = typeof lockHeader === "string" ? lockHeader : undefined;

      const updated = WopiService.writeFileBuffer(session, bodyBuffer, lockId);
      res.setHeader("X-WOPI-ItemVersion", String(updated.version));
      res.status(200).json({
        version: updated.version,
        sizeBytes: updated.sizeBytes,
      });
    } catch (err: any) {
      if (err?.statusCode === 409 && err?.currentLock) {
        res.setHeader("X-WOPI-Lock", err.currentLock);
      }
      next(err);
    }
  }
);

// LOCK / UNLOCK / REFRESH_LOCK / GET_LOCK
wopiRouter.post(
  "/files/:fileId",
  (req: Request, res: Response, next: NextFunction) => {
    try {
      const fileId = String(req.params.fileId);
      const session = WopiService.verifyWopiToken(
        extractWopiToken(req),
        fileId
      );
      const override = String(req.headers["x-wopi-override"] || "");
      const lockId = String(req.headers["x-wopi-lock"] || "");

      const result = WopiService.handleLockOperation(session, override, lockId);
      if (result.currentLock !== undefined) {
        res.setHeader("X-WOPI-Lock", result.currentLock);
      }
      res.status(result.status).end();
    } catch (err) {
      next(err);
    }
  }
);

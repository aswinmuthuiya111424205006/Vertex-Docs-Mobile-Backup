import { Router } from "express";
import multer from "multer";
import os from "os";
import { SignatureRequestController } from "../controllers/signature-request.controller";
import { authenticateToken } from "../middlewares/auth.middleware";
import {
  signaturePublicViewLimiter,
  signatureOtpLimiter,
  signatureSubmitLimiter,
  signatureDownloadLimiter,
} from "../middlewares/rate-limiter";

export const signatureRequestRouter = Router();

const upload = multer({
  dest: os.tmpdir(),
  limits: { fileSize: 50 * 1024 * 1024 }, // 50MB
});

// Public / Guest Signing Portal & Verification Endpoints (Token-authenticated + Rate-limited)
signatureRequestRouter.get(
  "/sign/:token",
  signaturePublicViewLimiter,
  SignatureRequestController.getSigningContext
);
signatureRequestRouter.post(
  "/sign/:token/otp/request",
  signatureOtpLimiter,
  SignatureRequestController.requestOtp
);
signatureRequestRouter.post(
  "/sign/:token/otp/verify",
  signatureOtpLimiter,
  SignatureRequestController.verifyOtp
);
signatureRequestRouter.post(
  "/sign/:token",
  signatureSubmitLimiter,
  SignatureRequestController.submitSignature
);
signatureRequestRouter.post(
  "/sign/:token/decline",
  signatureSubmitLimiter,
  SignatureRequestController.declineSignature
);
signatureRequestRouter.get(
  "/:id/download",
  signatureDownloadLimiter,
  SignatureRequestController.downloadDocument
);

// Authenticated sender & recipient dashboard routes
signatureRequestRouter.use(authenticateToken);

signatureRequestRouter.post("/", upload.single("file"), SignatureRequestController.createRequest);
signatureRequestRouter.get("/", SignatureRequestController.listRequests);
signatureRequestRouter.get("/:id", SignatureRequestController.getRequestById);
signatureRequestRouter.post("/:id/recipients", SignatureRequestController.addRecipients);
signatureRequestRouter.post("/:id/cancel", SignatureRequestController.cancelRequest);
signatureRequestRouter.post("/:id/remind", SignatureRequestController.sendReminder);

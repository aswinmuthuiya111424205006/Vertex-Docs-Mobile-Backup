import { Router } from "express";
import { AuthController } from "../controllers/auth.controller";
import { validateBody } from "../middlewares/validate.middleware";
import { authenticateToken, requireAal2 } from "../middlewares/auth.middleware";
import {
  loginIpLimiter,
  loginAccountLimiter,
  registerLimiter,
  registerOtpSendLimiter,
  registerOtpVerifyLimiter,
  passwordResetRequestLimiter,
  passwordResetVerifyLimiter,
  passwordResetSubmitLimiter,
} from "../middlewares/rate-limiter";
import {
  sendEmailOtpSchema,
  verifyEmailOtpSchema,
  registerSchema,
  loginSchema,
  googleAuthSchema,
  refreshTokenSchema,
  forgotPasswordSchema,
  verifyResetOtpSchema,
  resetPasswordSchema,
  changePasswordSchema,
  mfaEnrollSchema,
  mfaVerifySchema,
  mfaUnenrollSchema,
} from "../schemas/auth.schema";

export const authRouter = Router();

// 1. Sensitive credential endpoints with targeted rate limiting
authRouter.post(
  "/email-otp/send",
  registerOtpSendLimiter,
  validateBody(sendEmailOtpSchema),
  AuthController.sendRegistrationEmailOtp
);

authRouter.post(
  "/email-otp/verify",
  registerOtpVerifyLimiter,
  validateBody(verifyEmailOtpSchema),
  AuthController.verifyRegistrationEmailOtp
);

authRouter.post(
  "/register",
  registerLimiter,
  validateBody(registerSchema),
  AuthController.register
);

authRouter.post(
  "/login",
  loginIpLimiter,
  loginAccountLimiter,
  validateBody(loginSchema),
  AuthController.login
);

authRouter.post(
  "/google",
  loginIpLimiter,
  validateBody(googleAuthSchema),
  AuthController.googleAuth
);

// 2. High-frequency non-credential & session endpoints (exempt from login-attempt quotas)
authRouter.post("/refresh", validateBody(refreshTokenSchema), AuthController.refresh);
authRouter.post("/logout", validateBody(refreshTokenSchema), AuthController.logout);
authRouter.get("/me", authenticateToken, AuthController.me);
authRouter.post("/heartbeat", authenticateToken, AuthController.heartbeat);

// 3. Password recovery endpoints with targeted rate limiting
authRouter.post(
  "/forgot-password",
  passwordResetRequestLimiter,
  validateBody(forgotPasswordSchema),
  AuthController.forgotPassword
);

authRouter.post(
  "/verify-reset-otp",
  passwordResetVerifyLimiter,
  validateBody(verifyResetOtpSchema),
  AuthController.verifyResetOtp
);

authRouter.post(
  "/reset-password",
  passwordResetSubmitLimiter,
  validateBody(resetPasswordSchema),
  AuthController.resetPassword
);

// Phase 7: Account security, MFA & session management
authRouter.post(
  "/recovery/request",
  passwordResetRequestLimiter,
  validateBody(forgotPasswordSchema),
  AuthController.forgotPassword
);
authRouter.post(
  "/recovery/verify",
  passwordResetVerifyLimiter,
  validateBody(verifyResetOtpSchema),
  AuthController.verifyResetOtp
);

authRouter.get("/security/status", authenticateToken, AuthController.getSecurityStatus);
authRouter.post(
  "/mfa/enroll",
  authenticateToken,
  validateBody(mfaEnrollSchema),
  AuthController.enrollMfa
);
authRouter.post(
  "/mfa/verify",
  registerOtpVerifyLimiter,
  validateBody(mfaVerifySchema),
  AuthController.verifyMfa
);
authRouter.post(
  "/mfa/unenroll",
  authenticateToken,
  requireAal2,
  validateBody(mfaUnenrollSchema),
  AuthController.unenrollMfa
);

authRouter.post(
  "/change-password",
  authenticateToken,
  requireAal2,
  validateBody(changePasswordSchema),
  AuthController.changePassword
);
authRouter.get("/sessions", authenticateToken, AuthController.getSessions);
authRouter.delete("/sessions/:sessionId", authenticateToken, AuthController.revokeSession);
authRouter.post("/logout-all", authenticateToken, AuthController.logoutAll);

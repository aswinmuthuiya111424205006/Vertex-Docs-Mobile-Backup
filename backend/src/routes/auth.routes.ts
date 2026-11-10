import { Router } from "express";
import { AuthController } from "../controllers/auth.controller";
import { validateBody } from "../middlewares/validate.middleware";
import { authenticateToken } from "../middlewares/auth.middleware";
import {
  registerSchema,
  loginSchema,
  refreshTokenSchema,
  forgotPasswordSchema,
  resetPasswordSchema,
  changePasswordSchema,
} from "../schemas/auth.schema";

export const authRouter = Router();

authRouter.post("/register", validateBody(registerSchema), AuthController.register);
authRouter.post("/login", validateBody(loginSchema), AuthController.login);
authRouter.post("/refresh", validateBody(refreshTokenSchema), AuthController.refresh);
authRouter.post("/logout", validateBody(refreshTokenSchema), AuthController.logout);
authRouter.get("/me", authenticateToken, AuthController.me);
authRouter.post("/forgot-password", validateBody(forgotPasswordSchema), AuthController.forgotPassword);
authRouter.post("/reset-password", validateBody(resetPasswordSchema), AuthController.resetPassword);

// Phase 7: Account security and session management
authRouter.post(
  "/change-password",
  authenticateToken,
  validateBody(changePasswordSchema),
  AuthController.changePassword
);
authRouter.get("/sessions", authenticateToken, AuthController.getSessions);
authRouter.delete("/sessions/:sessionId", authenticateToken, AuthController.revokeSession);
authRouter.post("/logout-all", authenticateToken, AuthController.logoutAll);

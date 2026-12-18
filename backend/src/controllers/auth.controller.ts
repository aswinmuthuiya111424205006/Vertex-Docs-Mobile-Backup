import { Request, Response, NextFunction } from "express";
import { AuthService } from "../services/auth.service";
import { PresenceService } from "../services/presence.service";
import { TotpService } from "../services/totp.service";
import { verifyAccessToken } from "../utils/token";
import { resetAccountLoginAttempts } from "../middlewares/rate-limiter";

export class AuthController {
  public static async sendRegistrationEmailOtp(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const result = await AuthService.sendRegistrationEmailOtp(req.body.email);
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async verifyRegistrationEmailOtp(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const result = await AuthService.verifyRegistrationEmailOtp(req.body.email, req.body.otp);
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async register(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const result = await AuthService.register(req.body);
      res.status(201).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async login(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const result = await AuthService.login({
        ...req.body,
        ipAddress: req.ip,
        userAgent: req.get("user-agent"),
      });
      // Reset account failure counter on confirmed successful login
      if (req.body?.email && typeof req.body.email === "string") {
        resetAccountLoginAttempts(req.body.email);
      }
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async googleAuth(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const deviceInfo =
        typeof req.body?.deviceInfo === "string" && req.body.deviceInfo.trim().length > 0
          ? req.body.deviceInfo.trim()
          : req.get("user-agent");
      const result = await AuthService.googleAuth({
        ...req.body,
        deviceInfo,
        ipAddress: req.ip,
      });
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async refresh(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const result = await AuthService.refreshToken(req.body.refreshToken);
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async logout(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const result = await AuthService.logout(req.body.refreshToken);
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async me(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      // Identity is guaranteed by authenticateToken middleware attached to req.user
      const userId = req.user!.id;
      const user = await AuthService.getCurrentUser(userId);
      res.status(200).json({ user });
    } catch (err) {
      next(err);
    }
  }

  public static async heartbeat(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const userId = req.user!.id;
      const status = await PresenceService.recordHeartbeat(userId);
      res.status(200).json(status);
    } catch (err) {
      next(err);
    }
  }

  public static async forgotPassword(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const result = await AuthService.forgotPassword(req.body);
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async verifyResetOtp(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const result = await AuthService.verifyResetOtp(req.body);
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async resetPassword(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const result = await AuthService.resetPassword(req.body);
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async changePassword(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const userId = req.user!.id;
      const result = await AuthService.changePassword(userId, req.body);
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async getSessions(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const userId = req.user!.id;
      const currentToken = (req.headers["x-refresh-token"] as string) || req.body?.refreshToken;
      const sessions = await AuthService.getSessions(userId, currentToken);
      res.status(200).json({ sessions });
    } catch (err) {
      next(err);
    }
  }

  public static async revokeSession(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const userId = req.user!.id;
      const sessionId = Array.isArray(req.params.sessionId) ? req.params.sessionId[0] : req.params.sessionId;
      const result = await AuthService.revokeSession(userId, sessionId);
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async logoutAll(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const userId = req.user!.id;
      const result = await AuthService.logoutAll(userId);
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async getSecurityStatus(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const result = await TotpService.getSecurityStatus(
        req.user!.id,
        req.user!.aal || "aal1"
      );
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async enrollMfa(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const result = await TotpService.enrollTotp({
        userId: req.user!.id,
        email: req.user!.email,
        friendlyName: req.body?.friendlyName,
        ipAddress: req.ip,
      });
      res.status(201).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async verifyMfa(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const { factorId, mfaChallengeToken, code } = req.body;
      if (mfaChallengeToken) {
        const result = await TotpService.verifyTotpLogin({
          mfaChallengeToken,
          code,
          ipAddress: req.ip,
          userAgent: req.get("user-agent"),
        });
        res.status(200).json(result);
        return;
      }

      const authHeader = req.headers.authorization;
      if (!authHeader || !authHeader.startsWith("Bearer ")) {
        res.status(401).json({
          error: "Unauthorized",
          message: "Authentication token required to verify enrollment.",
        });
        return;
      }
      const payload = verifyAccessToken(authHeader.substring(7).trim());
      const result = await TotpService.verifyTotpEnrollment({
        userId: payload.sub,
        factorId,
        code,
        ipAddress: req.ip,
      });
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }

  public static async unenrollMfa(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const result = await TotpService.unenrollTotp({
        userId: req.user!.id,
        factorId: req.body.factorId,
        password: req.body.password,
        code: req.body.code,
        ipAddress: req.ip,
      });
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  }
}

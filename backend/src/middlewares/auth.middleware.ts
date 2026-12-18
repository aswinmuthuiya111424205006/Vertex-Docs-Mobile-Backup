import { Request, Response, NextFunction } from "express";
import { verifyAccessToken } from "../utils/token";
import { prisma } from "../lib/prisma";
import { resolveEffectivePermissions } from "../config/admin-rbac";

export async function authenticateToken(
  req: Request,
  res: Response,
  next: NextFunction
): Promise<void> {
  const authHeader = req.headers.authorization;
  let token: string | undefined;

  if (authHeader && authHeader.startsWith("Bearer ")) {
    token = authHeader.substring(7).trim();
  } else if (typeof req.query.token === "string" && req.query.token.trim().length > 0) {
    token = req.query.token.trim();
  }

  if (!token) {
    res.status(401).json({
      error: "Unauthorized",
      message: "Authentication token required",
    });
    return;
  }

  try {
    const payload = verifyAccessToken(token);

    // Verify user exists and is active in database
    const [user, verifiedFactorCount] = await Promise.all([
      prisma.user.findUnique({
        where: { id: payload.sub },
        select: {
          id: true,
          email: true,
          role: true,
          isActive: true,
          useCustomPermissions: true,
          customPermissions: true,
        },
      }),
      prisma.totpFactor.count({
        where: { userId: payload.sub, status: "VERIFIED" },
      }),
    ]);

    if (!user || !user.isActive) {
      res.status(401).json({
        error: "Unauthorized",
        message: "User account is invalid or deactivated",
      });
      return;
    }

    const mfaEnabled = verifiedFactorCount > 0;
    const tokenAal: "aal1" | "aal2" = payload.aal === "aal2" ? "aal2" : "aal1";

    // Attach verified identity and DB-resolved effective permissions
    req.user = {
      id: user.id,
      email: user.email,
      role: user.role,
      aal: tokenAal,
      mfaEnabled,
      effectivePermissions: [
        ...resolveEffectivePermissions(
          user.role,
          user.useCustomPermissions,
          user.customPermissions
        ),
      ],
    };

    next();
  } catch (err: any) {
    res.status(401).json({
      error: "Unauthorized",
      message: "Invalid or expired access token",
    });
  }
}

/**
 * Enforces AAL2 assurance when the authenticated user has MFA enabled.
 */
export function requireAal2(req: Request, res: Response, next: NextFunction): void {
  if (!req.user) {
    res.status(401).json({
      error: "Unauthorized",
      message: "Authentication required",
    });
    return;
  }

  if (req.user.mfaEnabled && req.user.aal !== "aal2") {
    res.status(403).json({
      error: "InsufficientAssurance",
      message: "Two-factor authentication (AAL2) verification is required for this action.",
    });
    return;
  }

  next();
}

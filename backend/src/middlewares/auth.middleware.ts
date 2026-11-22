import { Request, Response, NextFunction } from "express";
import { verifyAccessToken } from "../utils/token";
import { prisma } from "../lib/prisma";

export async function authenticateToken(
  req: Request,
  res: Response,
  next: NextFunction
): Promise<void> {
  if (req.query && req.query.token !== undefined) {
    res.status(400).json({
      error: "Bad Request",
      message: "Tokens in URL query parameters are not permitted. Use the Authorization: Bearer <token> header.",
    });
    return;
  }

  const authHeader = req.headers.authorization;
  let token: string | undefined;

  if (authHeader && authHeader.startsWith("Bearer ")) {
    token = authHeader.substring(7).trim();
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
    const user = await prisma.user.findUnique({
      where: { id: payload.sub },
      select: { id: true, email: true, role: true, isActive: true },
    });

    if (!user || !user.isActive) {
      res.status(401).json({
        error: "Unauthorized",
        message: "User account is invalid or deactivated",
      });
      return;
    }

    // Attach verified identity strictly from the token / database lookup
    req.user = {
      id: user.id,
      email: user.email,
      role: user.role,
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
 * Optional authentication middleware: Allows authenticated users while providing
 * a graceful guest/local user context for unauthenticated or offline operations
 * without returning HTTP 401.
 */
export async function optionalAuth(
  req: Request,
  res: Response,
  next: NextFunction
): Promise<void> {
  if (req.query && req.query.token !== undefined) {
    res.status(400).json({
      error: "Bad Request",
      message: "Tokens in URL query parameters are not permitted. Use the Authorization: Bearer <token> header.",
    });
    return;
  }

  const authHeader = req.headers.authorization;
  let token: string | undefined;

  if (authHeader && authHeader.startsWith("Bearer ")) {
    token = authHeader.substring(7).trim();
  }

  if (!token) {
    req.user = {
      id: "guest-local-user",
      email: "local@jmdoxs.vault",
      role: "USER",
    };
    next();
    return;
  }

  try {
    const payload = verifyAccessToken(token);
    const user = await prisma.user.findUnique({
      where: { id: payload.sub },
      select: { id: true, email: true, role: true, isActive: true },
    });

    if (user && user.isActive) {
      req.user = {
        id: user.id,
        email: user.email,
        role: user.role,
      };
    } else {
      req.user = {
        id: "guest-local-user",
        email: "local@jmdoxs.vault",
        role: "USER",
      };
    }
    next();
  } catch {
    req.user = {
      id: "guest-local-user",
      email: "local@jmdoxs.vault",
      role: "USER",
    };
    next();
  }
}


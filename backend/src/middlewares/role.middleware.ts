import { Request, Response, NextFunction } from "express";

export function requireAdmin(
  req: Request,
  res: Response,
  next: NextFunction
): void {
  const user = req.user;
  if (!user) {
    res.status(401).json({
      error: "Unauthorized",
      message: "Authentication required",
    });
    return;
  }

  const role = (user.role || "").toUpperCase();
  if (role !== "MAIN_ADMIN" && role !== "TEAM_ADMIN" && role !== "ADMIN") {
    res.status(403).json({
      error: "Forbidden",
      message: "Admin privileges required to access this resource",
    });
    return;
  }

  next();
}

export function requireMainAdmin(
  req: Request,
  res: Response,
  next: NextFunction
): void {
  const user = req.user;
  if (!user) {
    res.status(401).json({
      error: "Unauthorized",
      message: "Authentication required",
    });
    return;
  }

  const role = (user.role || "").toUpperCase();
  if (role !== "MAIN_ADMIN") {
    res.status(403).json({
      error: "Forbidden",
      message: "Main Administrator privileges required",
    });
    return;
  }

  next();
}

import { Request, Response, NextFunction } from "express";

interface RateLimitRecord {
  count: number;
  resetTime: number;
}

interface RateLimiterOptions {
  windowMs: number;
  max: number | ((req: Request) => number);
  message: string;
  keyGenerator?: (req: Request) => string;
  skip?: (req: Request) => boolean;
}

export function createRateLimiter(options: RateLimiterOptions) {
  const hits = new Map<string, RateLimitRecord>();

  // Periodically clean up expired entries every 5 minutes
  setInterval(() => {
    const now = Date.now();
    for (const [key, record] of hits.entries()) {
      if (record.resetTime <= now) {
        hits.delete(key);
      }
    }
  }, 5 * 60 * 1000).unref();

  return (req: Request, res: Response, next: NextFunction): void => {
    if (options.skip && options.skip(req)) {
      return next();
    }

    const key = options.keyGenerator
      ? options.keyGenerator(req)
      : (req as any).user?.id || req.ip || req.socket.remoteAddress || "global";

    const maxRequests = typeof options.max === "function" ? options.max(req) : options.max;
    const now = Date.now();

    let record = hits.get(key);
    if (!record || record.resetTime <= now) {
      record = {
        count: 1,
        resetTime: now + options.windowMs,
      };
      hits.set(key, record);
    } else {
      record.count += 1;
    }

    const remaining = Math.max(0, maxRequests - record.count);
    const resetSeconds = Math.ceil((record.resetTime - now) / 1000);

    res.setHeader("RateLimit-Limit", maxRequests);
    res.setHeader("RateLimit-Remaining", remaining);
    res.setHeader("RateLimit-Reset", resetSeconds);

    if (record.count > maxRequests) {
      res.setHeader("Retry-After", resetSeconds);
      res.status(429).json({
        error: "RateLimitExceeded",
        message: options.message,
        retryAfterSeconds: resetSeconds,
      });
      return;
    }

    next();
  };
}

/**
 * 1. Global API rate limiter: 300 requests per 15 minutes.
 */
export const globalApiLimiter = createRateLimiter({
  windowMs: 15 * 60 * 1000,
  max: 300,
  message: "Too many requests from this IP or user. Please try again after 15 minutes.",
  skip: (req) => req.path.startsWith("/api/health"),
});

/**
 * 2. Sensitive Authentication rate limiter: 15 attempts per 15 minutes.
 */
export const authRateLimiter = createRateLimiter({
  windowMs: 15 * 60 * 1000,
  max: 15,
  message: "Too many authentication attempts. Please try again after 15 minutes.",
  keyGenerator: (req) => `auth:${req.ip || req.socket.remoteAddress || "unknown"}`,
  skip: () => process.env.NODE_ENV === "test",
});

/**
 * 3. File Conversion & Transformation rate limiter:
 * 40 conversions / 15 min for Free users, 200 conversions / 15 min for Subscribers.
 */
export const conversionRateLimiter = createRateLimiter({
  windowMs: 15 * 60 * 1000,
  max: (req) => {
    const user = (req as any).user;
    if (user?.storagePlan === "SUBSCRIPTION" || user?.subscriptionStatus === "ACTIVE") {
      return 200;
    }
    return 40;
  },
  message: "Conversion rate limit reached. Please wait a few minutes or upgrade your plan.",
  keyGenerator: (req) => `conv:${(req as any).user?.id || req.ip || "anon"}`,
  skip: () => process.env.NODE_ENV === "test",
});

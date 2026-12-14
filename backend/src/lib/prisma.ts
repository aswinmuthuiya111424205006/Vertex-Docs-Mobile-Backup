import { PrismaClient } from "@prisma/client";

declare global {
  // eslint-disable-next-line no-var
  var __prisma: PrismaClient | undefined;
}

const DEFAULT_CONNECTION_LIMIT = 5;
const DEFAULT_POOL_TIMEOUT_SECONDS = 20;

/**
 * Ensures runtime PostgreSQL URLs enforce a bounded connection pool and,
 * when targeting PgBouncer/Supabase transaction pooler (port 6543),
 * enables `pgbouncer=true` so Prisma disables prepared statements safely.
 */
export function buildBoundedDatasourceUrl(rawUrl?: string): string | undefined {
  if (!rawUrl || !rawUrl.trim()) {
    return undefined;
  }

  try {
    const parsed = new URL(rawUrl);
    if (!parsed.protocol.startsWith("postgres")) {
      return rawUrl;
    }

    if (!parsed.searchParams.has("connection_limit")) {
      parsed.searchParams.set("connection_limit", String(DEFAULT_CONNECTION_LIMIT));
    }
    if (!parsed.searchParams.has("pool_timeout")) {
      parsed.searchParams.set("pool_timeout", String(DEFAULT_POOL_TIMEOUT_SECONDS));
    }
    if (parsed.port === "6543" && !parsed.searchParams.has("pgbouncer")) {
      parsed.searchParams.set("pgbouncer", "true");
    }

    return parsed.toString();
  } catch {
    return rawUrl;
  }
}

const datasourceUrl = buildBoundedDatasourceUrl(process.env.DATABASE_URL);

export const prisma =
  global.__prisma ||
  new PrismaClient({
    ...(datasourceUrl ? { datasources: { db: { url: datasourceUrl } } } : {}),
    log:
      process.env.NODE_ENV === "development"
        ? ["query", "error", "warn"]
        : ["error"],
  });

global.__prisma = prisma;

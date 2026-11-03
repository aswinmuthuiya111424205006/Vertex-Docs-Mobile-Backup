import dotenv from "dotenv";
import path from "path";
import { z } from "zod";

// Ensure .env is loaded from the project root
dotenv.config({ path: path.resolve(__dirname, "../../.env") });

const envSchema = z.object({
  NODE_ENV: z.enum(["development", "production", "test"]).default("development"),
  PORT: z.coerce.number().default(5000),
  DATABASE_URL: z.string().min(1, "DATABASE_URL is required"),
  JWT_ACCESS_SECRET: z.string().default("vertex-docs-dev-access-token-secret-key-32bytes-min"),
  JWT_REFRESH_SECRET: z.string().default("vertex-docs-dev-refresh-token-secret-key-32bytes-min"),
  JWT_ACCESS_EXPIRATION: z.string().default("15m"),
  JWT_REFRESH_EXPIRATION: z.string().default("7d"),
  STORAGE_LOCAL_PATH: z.string().default("./uploads"),
  STORAGE_DRIVER: z.enum(["local", "s3"]).default("local"),
  MAX_FILE_SIZE_BYTES: z.coerce.number().default(26214400),
  CORS_ORIGIN: z.string().default("*"),
  // AWS S3 ap-south-1 (Mumbai) Configuration
  AWS_REGION: z.string().default("ap-south-1"),
  AWS_S3_BUCKET: z.string().optional(),
  AWS_ACCESS_KEY_ID: z.string().optional(),
  AWS_SECRET_ACCESS_KEY: z.string().optional(),
});

const parsedEnv = envSchema.safeParse(process.env);

if (!parsedEnv.success) {
  console.error("Invalid environment configuration:");
  console.error(parsedEnv.error.format());
  process.exit(1);
}

export const env = parsedEnv.data;

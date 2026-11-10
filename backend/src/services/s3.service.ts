import {
  S3Client,
  PutObjectCommand,
  GetObjectCommand,
  DeleteObjectCommand,
  HeadObjectCommand,
} from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import { Readable } from "stream";
import { env } from "../config/environment";
import { AppError } from "../errors/app-error";

export interface S3Status {
  driver: string;
  configured: boolean;
  region: string;
  bucket: string | null;
  status: "ready" | "pending";
  message: string;
}

export interface S3UploadOptions {
  key: string;
  buffer: Buffer;
  contentType: string;
  originalFileName: string;
  metadata?: Record<string, string>;
}

export class S3Service {
  private static _client: S3Client | null = null;

  /**
   * Checks if Amazon S3 is fully configured with required credentials and bucket.
   */
  public static isConfigured(): boolean {
    return Boolean(
      env.AWS_S3_BUCKET &&
        env.AWS_S3_BUCKET.trim().length > 0 &&
        env.AWS_ACCESS_KEY_ID &&
        env.AWS_ACCESS_KEY_ID.trim().length > 0 &&
        env.AWS_SECRET_ACCESS_KEY &&
        env.AWS_SECRET_ACCESS_KEY.trim().length > 0
    );
  }

  /**
   * Returns current S3 integration status for health checks and diagnostics.
   * Never exposes raw access keys or full secrets.
   */
  public static getStatus(): S3Status {
    const configured = this.isConfigured();
    const bucket = env.AWS_S3_BUCKET;
    const maskedBucket = bucket && bucket.length > 4 ? `${bucket.substring(0, 3)}***` : null;

    return {
      driver: env.STORAGE_DRIVER,
      configured,
      region: env.AWS_REGION || "ap-south-1",
      bucket: maskedBucket,
      status: configured ? "ready" : "pending",
      message: configured
        ? "Amazon S3 cloud storage is configured and active in ap-south-1 (Mumbai)."
        : "Amazon S3 integration remains pending. AWS S3 bucket and IAM credentials not configured in environment variables.",
    };
  }

  /**
   * Gets or initializes the singleton S3Client instance.
   */
  private static getClient(): S3Client {
    if (!this.isConfigured()) {
      throw new AppError(
        503,
        "StoragePendingConfiguration",
        "Amazon S3 cloud storage integration remains pending. AWS S3 bucket and IAM credentials are not configured in environment variables."
      );
    }

    if (!this._client) {
      this._client = new S3Client({
        region: env.AWS_REGION || "ap-south-1",
        credentials: {
          accessKeyId: env.AWS_ACCESS_KEY_ID!,
          secretAccessKey: env.AWS_SECRET_ACCESS_KEY!,
        },
      });
    }

    return this._client;
  }

  /**
   * Constructs a secure, collision-free object key partitioned by user ID.
   */
  public static buildObjectKey(userId: string, storageKey: string, ext?: string | null): string {
    const cleanExt = ext ? (ext.startsWith(".") ? ext : `.${ext}`).toLowerCase() : "";
    return `documents/${userId}/${storageKey}${cleanExt}`;
  }

  /**
   * Uploads a document to the private Amazon S3 bucket with 256-bit AES encryption.
   */
  public static async uploadObject(options: S3UploadOptions): Promise<{ key: string; location: string }> {
    const client = this.getClient();
    const bucket = env.AWS_S3_BUCKET!;

    const command = new PutObjectCommand({
      Bucket: bucket,
      Key: options.key,
      Body: options.buffer,
      ContentType: options.contentType,
      ServerSideEncryption: "AES256",
      Metadata: {
        "original-name": encodeURIComponent(options.originalFileName),
        ...(options.metadata || {}),
      },
    });

    await client.send(command);

    return {
      key: options.key,
      location: `s3://${bucket}/${options.key}`,
    };
  }

  /**
   * Retrieves an object stream from S3 for streaming downloads.
   */
  public static async getObjectStream(key: string): Promise<{ stream: Readable; contentType: string; contentLength?: number }> {
    const client = this.getClient();
    const bucket = env.AWS_S3_BUCKET!;

    const command = new GetObjectCommand({
      Bucket: bucket,
      Key: key,
    });

    const response = await client.send(command);

    if (!response.Body) {
      throw new AppError(404, "NotFound", "The requested document object was not found in cloud storage.");
    }

    return {
      stream: response.Body as Readable,
      contentType: response.ContentType || "application/octet-stream",
      contentLength: response.ContentLength,
    };
  }

  /**
   * Retrieves an object from S3 as a Buffer.
   */
  public static async getObjectBuffer(key: string): Promise<Buffer> {
    const { stream } = await this.getObjectStream(key);
    const chunks: Buffer[] = [];
    for await (const chunk of stream) {
      chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk));
    }
    return Buffer.concat(chunks);
  }

  /**
   * Generates a secure, temporary presigned download URL (default: 15 minutes).
   * URL enforces private access and sets content-disposition with safe filename.
   */
  public static async generatePresignedDownloadUrl(
    key: string,
    originalFileName: string,
    expiresInSeconds: number = 900
  ): Promise<string> {
    const client = this.getClient();
    const bucket = env.AWS_S3_BUCKET!;

    const sanitizedFileName = originalFileName.replace(/["\r\n\\]/g, "_");

    const command = new GetObjectCommand({
      Bucket: bucket,
      Key: key,
      ResponseContentDisposition: `attachment; filename="${sanitizedFileName}"`,
    });

    return await getSignedUrl(client, command, { expiresIn: expiresInSeconds });
  }

  /**
   * Deletes an object permanently from Amazon S3.
   */
  public static async deleteObject(key: string): Promise<void> {
    const client = this.getClient();
    const bucket = env.AWS_S3_BUCKET!;

    const command = new DeleteObjectCommand({
      Bucket: bucket,
      Key: key,
    });

    await client.send(command);
  }

  /**
   * Verifies existence and size of an object in S3.
   */
  public static async headObject(key: string): Promise<{ sizeBytes: number; contentType: string }> {
    const client = this.getClient();
    const bucket = env.AWS_S3_BUCKET!;

    const command = new HeadObjectCommand({
      Bucket: bucket,
      Key: key,
    });

    const response = await client.send(command);

    return {
      sizeBytes: response.ContentLength || 0,
      contentType: response.ContentType || "application/octet-stream",
    };
  }
}

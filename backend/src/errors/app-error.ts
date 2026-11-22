export class AppError extends Error {
  public readonly statusCode: number;
  public readonly errorType: string;
  public readonly code?: string;

  constructor(statusCode: number, errorType: string, message: string, code?: string) {
    super(message);
    this.statusCode = statusCode;
    this.errorType = errorType;
    this.code = code || errorType;
    Object.setPrototypeOf(this, new.target.prototype);
  }
}

export class AppError extends Error {
  public readonly statusCode: number;
  public readonly errorType: string;
  public readonly details?: Record<string, any>;

  constructor(
    statusCode: number,
    errorType: string,
    message: string,
    details?: Record<string, any>
  ) {
    super(message);
    this.statusCode = statusCode;
    this.errorType = errorType;
    this.details = details;
    Object.setPrototypeOf(this, new.target.prototype);
  }
}

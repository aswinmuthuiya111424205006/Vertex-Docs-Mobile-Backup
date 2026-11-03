import nodemailer from "nodemailer";

export interface EmailSendResult {
  delivered: boolean;
  messageId?: string;
  reason?: string;
}

export class EmailService {
  /**
   * Checks whether SMTP transport is configured via environment variables.
   */
  public static isConfigured(): boolean {
    const host = process.env.SMTP_HOST;
    const user = process.env.SMTP_USER;
    const pass = process.env.SMTP_PASS;

    return Boolean(host && user && pass && host !== "smtp.example.com");
  }

  /**
   * Sends a password reset notification containing the single-use reset code.
   * If SMTP is not configured, logs the code safely to the development console.
   */
  public static async sendPasswordResetEmail(
    toEmail: string,
    resetCode: string
  ): Promise<EmailSendResult> {
    if (!this.isConfigured()) {
      if (process.env.NODE_ENV !== "test") {
        console.warn(
          `[EmailService] SMTP is not configured in .env. Password reset code for <${toEmail}> is: [ ${resetCode} ] (Expires in 15 minutes).`
        );
      }
      return {
        delivered: false,
        reason: "SMTP is not configured in server environment.",
      };
    }

    try {
      const port = parseInt(process.env.SMTP_PORT || "587", 10);
      const secure = process.env.SMTP_SECURE === "true" || port === 465;

      const transporter = nodemailer.createTransport({
        host: process.env.SMTP_HOST,
        port,
        secure,
        auth: {
          user: process.env.SMTP_USER,
          pass: process.env.SMTP_PASS,
        },
      });

      const fromAddress =
        process.env.EMAIL_FROM || "Vertex Docs <no-reply@vertexdocs.com>";

      const info = await transporter.sendMail({
        from: fromAddress,
        to: toEmail,
        subject: "Vertex Docs — Password Reset Code",
        text: `Your Vertex Docs password reset code is: ${resetCode}\n\nThis single-use code will expire in 15 minutes.\nIf you did not request this reset, you can safely ignore this email.`,
        html: `
          <div style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; max-width: 520px; margin: 0 auto; padding: 24px; border: 1px solid #E2E8F0; border-radius: 12px; background: #ffffff;">
            <div style="text-align: center; margin-bottom: 24px;">
              <h2 style="color: #081B3A; margin: 0; font-size: 24px; font-weight: 800;">Vertex Docs Mobile</h2>
              <p style="color: #64748B; font-size: 14px; margin-top: 4px;">Document Vault Security</p>
            </div>
            <p style="color: #172554; font-size: 15px; line-height: 1.5;">Hello,</p>
            <p style="color: #172554; font-size: 15px; line-height: 1.5;">We received a request to reset the password for your Vertex Docs account (<strong>${toEmail}</strong>).</p>
            <div style="margin: 28px 0; padding: 20px; background: #F7F9FC; border: 1px dashed #2563EB; border-radius: 10px; text-align: center;">
              <span style="font-size: 13px; font-weight: 600; text-transform: uppercase; color: #64748B; letter-spacing: 1px; display: block; margin-bottom: 8px;">Single-Use Reset Code</span>
              <span style="font-size: 32px; font-weight: 800; letter-spacing: 6px; color: #081B3A; font-family: monospace;">${resetCode}</span>
            </div>
            <p style="color: #64748B; font-size: 13px; line-height: 1.5;">This code will expire in <strong>15 minutes</strong> and can only be used once. If you did not request a password reset, no action is required.</p>
            <hr style="border: none; border-top: 1px solid #E2E8F0; margin: 24px 0;" />
            <p style="color: #94A3B8; font-size: 12px; text-align: center; margin: 0;">Vertex Docs Mobile • End-to-End Document Encryption</p>
          </div>
        `,
      });

      return {
        delivered: true,
        messageId: info.messageId,
      };
    } catch (err: any) {
      console.error("[EmailService] Failed to send email via SMTP:", err.message);
      return {
        delivered: false,
        reason: `SMTP dispatch error: ${err.message}`,
      };
    }
  }
}

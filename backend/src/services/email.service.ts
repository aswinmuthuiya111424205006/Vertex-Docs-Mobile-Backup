import nodemailer from "nodemailer";

export interface EmailSendResult {
  delivered: boolean;
  status?: "PENDING" | "ACCEPTED" | "FAILED";
  messageId?: string;
  reason?: string;
}

export class EmailService {
  /**
   * Optional test hook to intercept invitation emails without sending real SMTP traffic.
   */
  public static invitationSendOverride:
    | ((params: {
        toEmail: string;
        recipientName: string;
        senderName: string;
        documentTitle: string;
        signingUrl: string;
      }) => Promise<EmailSendResult & { signingUrl: string }>)
    | null = null;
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

  /**
   * Sends a document signature invitation email with a secure signing link.
   * If SMTP is not configured, logs the invitation link safely to the development console.
   */
  public static async sendSignatureInvitationEmail(
    toEmail: string,
    recipientName: string,
    senderName: string,
    documentTitle: string,
    signingUrl: string,
    message?: string,
    expiresAt?: Date
  ): Promise<EmailSendResult & { signingUrl: string }> {
    if (this.invitationSendOverride) {
      return this.invitationSendOverride({
        toEmail,
        recipientName,
        senderName,
        documentTitle,
        signingUrl,
      });
    }

    if (!this.isConfigured()) {
      if (process.env.NODE_ENV !== "test") {
        console.warn(
          `[EmailService] SMTP is not configured. Signature invitation link generated for <${toEmail}>.`
        );
      }
      return {
        delivered: false,
        status: "FAILED",
        reason: "SMTP is not configured in server environment.",
        signingUrl,
      };
    }

    try {
      const port = parseInt(process.env.SMTP_PORT || "587", 10);
      const secure = process.env.SMTP_SECURE === "true" || port === 465;

      const transporter = nodemailer.createTransport({
        host: process.env.SMTP_HOST,
        port,
        secure,
        connectionTimeout: 10000,
        greetingTimeout: 10000,
        socketTimeout: 15000,
        auth: {
          user: process.env.SMTP_USER,
          pass: process.env.SMTP_PASS,
        },
      });

      const fromAddress =
        process.env.EMAIL_FROM || "Vertex Docs Signatures <signatures@vertexdocs.com>";

      const expirationText = expiresAt
        ? `This signing link will expire on ${expiresAt.toLocaleDateString()} at ${expiresAt.toLocaleTimeString()}.`
        : "Please review and sign this document at your earliest convenience.";

      const customMessageHtml = message
        ? `<div style="margin: 16px 0; padding: 14px; background: #F1F5F9; border-left: 4px solid #6366F1; border-radius: 4px; font-style: italic; color: #334155; font-size: 14px;">"${message}"</div>`
        : "";

      const info = await transporter.sendMail({
        from: fromAddress,
        to: toEmail,
        subject: `Action Required: Signature requested by ${senderName} on "${documentTitle}"`,
        text: `Hello ${recipientName},\n\n${senderName} has requested your signature on "${documentTitle}".\n\nReview and sign your document here:\n${signingUrl}\n\n${expirationText}\n\nVertex Docs Mobile Security`,
        html: `
          <div style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; max-width: 540px; margin: 0 auto; padding: 24px; border: 1px solid #E2E8F0; border-radius: 12px; background: #ffffff;">
            <div style="text-align: center; margin-bottom: 24px;">
              <h2 style="color: #4F46E5; margin: 0; font-size: 24px; font-weight: 800;">Vertex Docs Signatures</h2>
              <p style="color: #64748B; font-size: 14px; margin-top: 4px;">Verified Digital Document Signing</p>
            </div>
            <p style="color: #1E293B; font-size: 15px; line-height: 1.5;">Hello <strong>${recipientName}</strong>,</p>
            <p style="color: #1E293B; font-size: 15px; line-height: 1.5;"><strong>${senderName}</strong> has sent you a document to review and digitally sign:</p>
            <div style="margin: 20px 0; padding: 16px; background: #F8FAFC; border: 1px solid #E2E8F0; border-radius: 8px;">
              <div style="font-weight: 700; color: #0F172A; font-size: 16px;">📄 ${documentTitle}</div>
              ${customMessageHtml}
            </div>
            <div style="text-align: center; margin: 30px 0;">
              <a href="${signingUrl}" style="background-color: #6366F1; color: #ffffff; padding: 14px 32px; border-radius: 8px; font-weight: 700; font-size: 15px; text-decoration: none; display: inline-block; box-shadow: 0 4px 12px rgba(99, 102, 241, 0.25);">Review & Sign Document</a>
            </div>
            <p style="color: #64748B; font-size: 13px; line-height: 1.5; text-align: center;">${expirationText}</p>
            <p style="color: #94A3B8; font-size: 11px; word-break: break-all; text-align: center; margin-top: 12px;">Link: ${signingUrl}</p>
            <hr style="border: none; border-top: 1px solid #E2E8F0; margin: 24px 0;" />
            <p style="color: #94A3B8; font-size: 12px; text-align: center; margin: 0;">Vertex Docs Mobile • Certified Audit Trail & Recipient Authentication</p>
          </div>
        `,
      });

      const rejected = Array.isArray(info.rejected) ? info.rejected : [];
      const accepted = Array.isArray(info.accepted) ? info.accepted : [];

      if (rejected.length > 0 && accepted.length === 0) {
        return {
          delivered: false,
          status: "FAILED",
          reason: `Recipient rejected by SMTP server.`,
          signingUrl,
        };
      }

      return {
        delivered: true,
        status: "ACCEPTED",
        messageId: info.messageId,
        signingUrl,
      };
    } catch (err: any) {
      console.error("[EmailService] Failed to send signature invitation:", err.message);
      return {
        delivered: false,
        status: "FAILED",
        reason: `SMTP dispatch error: ${err.message}`,
        signingUrl,
      };
    }
  }

  /**
   * Sends a notification when a document signature request is fully executed and completed.
   */
  public static async sendSignatureCompletionEmail(
    toEmail: string,
    recipientName: string,
    documentTitle: string,
    downloadUrl: string
  ): Promise<EmailSendResult> {
    if (!this.isConfigured()) {
      if (process.env.NODE_ENV !== "test") {
        console.warn(
          `[EmailService] SMTP is not configured. Completion notification for <${toEmail}>: Document "${documentTitle}" is fully signed.`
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
        process.env.EMAIL_FROM || "Vertex Docs Signatures <signatures@vertexdocs.com>";

      const info = await transporter.sendMail({
        from: fromAddress,
        to: toEmail,
        subject: `Completed: "${documentTitle}" has been fully signed`,
        text: `Hello ${recipientName},\n\nAll recipients have completed signing "${documentTitle}".\n\nYou can download the completed document and audit certificate here:\n${downloadUrl}\n\nVertex Docs Mobile`,
        html: `
          <div style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; max-width: 540px; margin: 0 auto; padding: 24px; border: 1px solid #E2E8F0; border-radius: 12px; background: #ffffff;">
            <div style="text-align: center; margin-bottom: 24px;">
              <h2 style="color: #10B981; margin: 0; font-size: 24px; font-weight: 800;">Document Fully Signed</h2>
              <p style="color: #64748B; font-size: 14px; margin-top: 4px;">Audit Trail & Completion Certificate Attached</p>
            </div>
            <p style="color: #1E293B; font-size: 15px; line-height: 1.5;">Hello <strong>${recipientName}</strong>,</p>
            <p style="color: #1E293B; font-size: 15px; line-height: 1.5;">Great news! All participants have successfully signed <strong>"${documentTitle}"</strong>.</p>
            <div style="text-align: center; margin: 30px 0;">
              <a href="${downloadUrl}" style="background-color: #10B981; color: #ffffff; padding: 14px 32px; border-radius: 8px; font-weight: 700; font-size: 15px; text-decoration: none; display: inline-block;">Download Completed PDF</a>
            </div>
            <hr style="border: none; border-top: 1px solid #E2E8F0; margin: 24px 0;" />
            <p style="color: #94A3B8; font-size: 12px; text-align: center; margin: 0;">Vertex Docs Mobile • Immutable Audit Trail</p>
          </div>
        `,
      });

      return {
        delivered: true,
        messageId: info.messageId,
      };
    } catch (err: any) {
      console.error("[EmailService] Failed to send completion email:", err.message);
      return {
        delivered: false,
        reason: `SMTP dispatch error: ${err.message}`,
      };
    }
  }
}

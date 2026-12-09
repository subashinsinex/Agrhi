const logger = require("./logger");
const nodemailer = require("nodemailer");
const website = process.env.WEBSITE_URL;
const emailTemplates = require("./emailTemplates");
const { getLocationFromIP } = require("./ipGeolocation");

function singleRecipient(email) {
  if (typeof email !== "string" || email.length > 254) throw new Error("Invalid email recipient");
  const [local, domain, ...extra] = email.split("@");
  const labels = domain?.split(".");
  if (extra.length || !local || local.length > 64 || !/^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+$/i.test(local) ||
      local.startsWith(".") || local.endsWith(".") || local.includes("..") || !labels || labels.length < 2 ||
      labels.some(label => !/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/i.test(label))) {
    throw new Error("Invalid email recipient");
  }
  return { address: email };
}

class EmailService {
  constructor() {
    this.transporter = nodemailer.createTransport({
      host: "smtpout.secureserver.net",
      port: 465,
      secure: true,
      dnsTimeout: 5000,
      connectionTimeout: 10000,
      greetingTimeout: 10000,
      disableFileAccess: true,
      disableUrlAccess: true,
      auth: {
        user: process.env.EMAIL_USER,
        pass: process.env.EMAIL_PASSWORD,
      },
    });
  }

  async sendAccountDeletionEmail(to, code) {
    try {
      await this.transporter.sendMail({
        from: `"AGRHI" <${process.env.EMAIL_USER}>`,
        to: singleRecipient(to),
        subject: code ? 'AGRHI account deletion verification' : 'AGRHI account deletion completed',
        text: code
          ? `Your AGRHI deletion verification code is ${code}. It expires in 10 minutes. If you did not request this, ignore this message.`
          : 'AGRHI has processed your account deletion request.',
      });
    } catch (error) {
      logger.error("Account deletion email delivery failed", {
        code: error.code,
        command: error.command,
      });
      throw Object.assign(new Error('Unable to send account deletion email'), { status: 503 });
    }
  }

  // Password reset email
  async sendPasswordResetEmail({
    to,
    username,
    resetToken,
    mobile,
    ipAddress,
  }) {
    try {
      const resetUrl = `https://${website}/reset-password#token=${resetToken}`;

      const location = "Unavailable";

      const timestamp = new Date().toLocaleString("en-IN", {
        timeZone: "Asia/Kolkata",
        dateStyle: "medium",
        timeStyle: "short",
      });

      const html = emailTemplates.passwordResetTemplate({
        username,
        resetUrl,
        mobile,
        ipAddress,
        location,
        timestamp,
      });

      await this.transporter.sendMail({
        from: `"Agrhi - No Reply" <${process.env.EMAIL_USER}>`,
        to: singleRecipient(to),
        subject: "Reset Your Password - Agrhi",
        html,
      });

      logger.info("Password reset email sent");
      return true;
    } catch (error) {
      logger.error("Password reset email failed");
      return false;
    }
  }

  // Password changed confirmation
  async sendPasswordChangedEmail({ to, username, ipAddress, timestamp }) {
    try {
      const location = "Unavailable";

      const formattedTimestamp =
        timestamp ||
        new Date().toLocaleString("en-IN", {
          timeZone: "Asia/Kolkata",
          dateStyle: "medium",
          timeStyle: "short",
        });

      const html = emailTemplates.passwordChangedTemplate({
        username,
        ipAddress,
        location,
        timestamp: formattedTimestamp,
      });

      await this.transporter.sendMail({
        from: `"Agrhi - No Reply" <${process.env.EMAIL_USER}>`,
        to: singleRecipient(to),
        subject: "Password Changed Successfully - Agrhi",
        html,
      });

      logger.info("Password change email sent");
      return true;
    } catch (error) {
      logger.error("Password change email failed");
      return false;
    }
  }

  // Email verification OTP
  async sendEmailVerificationOTP({ to, username, otp, ipAddress }) {
    try {
      const location = await getLocationFromIP(ipAddress);

      const timestamp = new Date().toLocaleString("en-IN", {
        timeZone: "Asia/Kolkata",
        dateStyle: "medium",
        timeStyle: "short",
      });

      const html = emailTemplates.emailVerificationOTPTemplate({
        username,
        otp,
        ipAddress,
        location,
        timestamp,
      });

      await this.transporter.sendMail({
        from: `"Agrhi - No Reply" <${process.env.EMAIL_USER}>`,
        to: singleRecipient(to),
        subject: "Verify Your Email - Agrhi",
        html,
      });

      logger.info(`Email verification OTP sent to ${to}`); 
      return true;
    } catch (error) {
      logger.error("Email verification OTP error:", error); 
      return false;
    }
  }

  // Email verified confirmation
  async sendEmailVerifiedConfirmation({ to, username, ipAddress, timestamp }) {
    try {
      const location = await getLocationFromIP(ipAddress);

      const formattedTimestamp =
        timestamp ||
        new Date().toLocaleString("en-IN", {
          timeZone: "Asia/Kolkata",
          dateStyle: "medium",
          timeStyle: "short",
        });

      const html = emailTemplates.emailVerifiedTemplate({
        username,
        ipAddress,
        location,
        timestamp: formattedTimestamp,
      });

      await this.transporter.sendMail({
        from: `"Agrhi - No Reply" <${process.env.EMAIL_USER}>`,
        to: singleRecipient(to),
        subject: "Email Verified Successfully - Agrhi",
        html,
      });

      logger.info(`Email verified confirmation sent to ${to}`); 
      return true;
    } catch (error) {
      logger.error("Email verified confirmation error:", error); 
      return false;
    }
  }

  // Test connection
  async testConnection() {
    try {
      await this.transporter.verify();
      logger.info("📧 Email service started successfully"); 
      return true;
    } catch (error) {
      logger.error("Email service error:", error); 
      return false;
    }
  }
}

module.exports = new EmailService();

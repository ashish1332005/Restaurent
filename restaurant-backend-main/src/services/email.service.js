const nodemailer = require('nodemailer');

let cachedTransporter = null;

const getSmtpConfig = () => {
    const user = String(process.env.SMTP_USER || '').trim();
    const pass = String(process.env.SMTP_PASS || '').replace(/\s+/g, '').trim();
    const host = String(process.env.SMTP_HOST || '').trim();
    const port = Number(process.env.SMTP_PORT || 465);
    return { user, pass, host, port };
};

const isBrevoConfigured = () => Boolean(String(process.env.BREVO_API_KEY || '').trim());
const isResendConfigured = () => Boolean(String(process.env.RESEND_API_KEY || '').trim());

const isEmailConfigured = () => {
    const { user, pass } = getSmtpConfig();
    return isBrevoConfigured() || isResendConfigured() || Boolean(user && pass);
};

const sendViaBrevo = async ({ to, subject, text, html }) => {
    const apiKey = String(process.env.BREVO_API_KEY || '').trim();
    const senderEmail = String(
        process.env.BREVO_FROM_EMAIL || process.env.SMTP_USER || 'ashishsharma01710171@gmail.com'
    ).trim();
    const senderName = String(process.env.BREVO_FROM_NAME || 'Mehmaan Restaurant OS').trim();
    const resp = await fetch('https://api.brevo.com/v3/smtp/email', {
        method: 'POST',
        headers: {
            'api-key': apiKey,
            'Content-Type': 'application/json',
            Accept: 'application/json'
        },
        body: JSON.stringify({
            sender: { name: senderName, email: senderEmail },
            to: [{ email: to }],
            subject,
            textContent: text,
            htmlContent: html
        })
    });
    if (!resp.ok) {
        const errBody = await resp.text().catch(() => '');
        const error = new Error(`Brevo email failed (${resp.status}): ${errBody.slice(0, 180)}`);
        error.statusCode = 502;
        throw error;
    }
    return true;
};

const sendViaResend = async ({ to, subject, text, html }) => {
    const apiKey = String(process.env.RESEND_API_KEY || '').trim();
    const from = String(process.env.RESEND_FROM || 'Mehmaan OS <onboarding@resend.dev>').trim();
    const resp = await fetch('https://api.resend.com/emails', {
        method: 'POST',
        headers: {
            Authorization: `Bearer ${apiKey}`,
            'Content-Type': 'application/json'
        },
        body: JSON.stringify({ from, to: [to], subject, text, html })
    });
    if (!resp.ok) {
        const errBody = await resp.text().catch(() => '');
        const error = new Error(`Resend email failed (${resp.status}): ${errBody.slice(0, 180)}`);
        error.statusCode = 502;
        throw error;
    }
    return true;
};

const getTransporter = () => {
    if (cachedTransporter) return cachedTransporter;
    const { user, pass, host, port } = getSmtpConfig();
    if (!user || !pass) return null;

    cachedTransporter = host
        ? nodemailer.createTransport({
              host,
              port,
              secure: port === 465,
              pool: true,
              maxConnections: 3,
              connectionTimeout: 8000,
              greetingTimeout: 8000,
              socketTimeout: 10000,
              auth: { user, pass }
          })
        : nodemailer.createTransport({
              service: 'gmail',
              pool: true,
              maxConnections: 3,
              connectionTimeout: 8000,
              greetingTimeout: 8000,
              socketTimeout: 10000,
              auth: { user, pass }
          });
    return cachedTransporter;
};

const fromAddress = () => {
    const { user } = getSmtpConfig();
    return process.env.SMTP_FROM || `"Mehmaan Restaurant OS" <${user}>`;
};

exports.isEmailConfigured = isEmailConfigured;

exports.sendVerificationOtpEmail = async ({ to, name = 'Owner', otp }) => {
    const subject = `${otp} is your Mehmaan Restaurant OS verification code`;
    const text = `Your Mehmaan Restaurant OS email verification OTP is ${otp}. Valid for 10 minutes.`;
    const html = `
      <div style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; max-width: 520px; margin: 0 auto; padding: 24px; background: #f8fafc; border-radius: 16px;">
        <div style="background: #0f172a; color: #ffffff; padding: 20px 24px; border-radius: 12px 12px 0 0;">
          <h2 style="margin: 0; font-size: 20px; color: #fbbf24;">Mehmaan Restaurant OS</h2>
          <p style="margin: 4px 0 0; font-size: 13px; color: #cbd5e1;">Email Authentication & Verification</p>
        </div>
        <div style="background: #ffffff; padding: 28px 24px; border-radius: 0 0 12px 12px; border: 1px solid #e2e8f0; border-top: none;">
          <p style="margin: 0 0 12px; color: #334155; font-size: 15px;">Namaste <strong>${name}</strong>,</p>
          <p style="margin: 0 0 20px; color: #475569; font-size: 14px; line-height: 1.5;">
            Use the 6-digit verification code below to authenticate your email address and sign in to your Restaurant OS workspace:
          </p>
          <div style="text-align: center; margin: 24px 0;">
            <span style="display: inline-block; font-size: 32px; font-weight: 800; letter-spacing: 8px; color: #0f172a; background: #fef3c7; border: 1px solid #f59e0b; padding: 14px 28px; border-radius: 12px;">
              ${otp}
            </span>
          </div>
          <p style="margin: 0; color: #64748b; font-size: 12.5px;">
            This OTP is valid for <strong>10 minutes</strong>. If you did not request this login, you can safely ignore this email.
          </p>
        </div>
      </div>
    `;

    // 1. Prefer Brevo HTTPS API (free 300/day, sends to ANY email without buying a domain!)
    if (isBrevoConfigured()) {
        await sendViaBrevo({ to, subject, text, html });
        return;
    }

    // 2. Prefer HTTPS Resend API (works on Render Free Tier where SMTP ports are blocked)
    if (isResendConfigured()) {
        await sendViaResend({ to, subject, text, html });
        return;
    }

    const transporter = getTransporter();
    if (!transporter) {
        const error = new Error(
            'Email service is not configured on the server. Please add RESEND_API_KEY in Render Environment Variables.'
        );
        error.statusCode = 503;
        throw error;
    }

    try {
        await transporter.sendMail({
            from: fromAddress(),
            to,
            subject,
            text,
            html
        });
    } catch (err) {
        const error = new Error(
            'Could not reach email server (SMTP blocked on Render). Add free RESEND_API_KEY or use Google Sign-In / Phone + Password.'
        );
        error.statusCode = 503;
        error.cause = err;
        throw error;
    }
};

exports.sendLoginConfirmationEmail = async ({
    to,
    name = 'Owner',
    restaurantName = 'Your Restaurant',
    provider = 'Google',
    isNewAccount = false
}) => {
    const transporter = getTransporter();
    if (!transporter || !to) return;

    const title = isNewAccount
        ? `Welcome to Mehmaan OS — ${restaurantName} is Ready!`
        : `New ${provider} Sign-In to ${restaurantName}`;
    const bodyText = isNewAccount
        ? `Your restaurant workspace <strong>${restaurantName}</strong> has been created with a 30-day free Pro trial and verified via ${provider}.`
        : `You successfully signed in to <strong>${restaurantName}</strong> using ${provider} authentication.`;

    const html = `
      <div style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; max-width: 520px; margin: 0 auto; padding: 24px; background: #f8fafc; border-radius: 16px;">
        <div style="background: #0f172a; color: #ffffff; padding: 20px 24px; border-radius: 12px 12px 0 0;">
          <h2 style="margin: 0; font-size: 20px; color: #fbbf24;">Mehmaan Restaurant OS</h2>
          <p style="margin: 4px 0 0; font-size: 13px; color: #cbd5e1;">Account Security Notification</p>
        </div>
        <div style="background: #ffffff; padding: 24px; border-radius: 0 0 12px 12px; border: 1px solid #e2e8f0; border-top: none;">
          <p style="margin: 0 0 12px; color: #334155; font-size: 15px;">Namaste <strong>${name}</strong>,</p>
          <p style="margin: 0 0 16px; color: #475569; font-size: 14px; line-height: 1.55;">${bodyText}</p>
          <p style="margin: 0; color: #64748b; font-size: 12.5px;">
            Time: ${new Date().toLocaleString('en-IN', { timeZone: 'Asia/Kolkata' })} IST
          </p>
        </div>
      </div>
    `;

    try {
        await transporter.sendMail({
            from: fromAddress(),
            to,
            subject: title,
            text: `${title} - Time: ${new Date().toISOString()}`,
            html
        });
    } catch (error) {
        console.warn('Non-blocking login email failed:', error.message);
    }
};

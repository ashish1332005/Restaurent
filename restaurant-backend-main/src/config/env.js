const dotenv = require('dotenv');
dotenv.config();
const validateEnv = () => {
  const errors = [];
  const production = process.env.NODE_ENV === 'production';
  if (!process.env.MONGO_URI || /USER:PASSWORD|cluster\.example/i.test(process.env.MONGO_URI)) {
    errors.push('MONGO_URI must be configured');
  }
  if (!process.env.JWT_SECRET) {
    errors.push('JWT_SECRET must be configured');
  } else if (process.env.JWT_SECRET.length < 32) {
    console.warn('Warning: JWT_SECRET is shorter than 32 characters.');
  }
  if (!process.env.JWT_EXPIRE) {
    process.env.JWT_EXPIRE = '7d';
  }
  if (!process.env.CORS_ORIGIN) {
    process.env.CORS_ORIGIN = 'https://ashish1332005.github.io,https://restaurent-2-xq6f.onrender.com';
  }
  const port = Number(process.env.PORT || 5000);
  if (!Number.isInteger(port) || port < 1 || port > 65535) errors.push('PORT must be between 1 and 65535');
  if (process.env.RAZORPAY_ENABLED === 'true' && (!process.env.RAZORPAY_KEY_ID || !process.env.RAZORPAY_KEY_SECRET || !process.env.RAZORPAY_WEBHOOK_SECRET)) errors.push('RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET and RAZORPAY_WEBHOOK_SECRET are required when Razorpay is enabled');
  if (errors.length) throw new Error(`Environment validation failed: ${errors.join('; ')}`);
  return { port, production };
};
module.exports = { validateEnv };

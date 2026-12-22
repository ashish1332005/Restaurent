const User = require('../../models/User.model');
const Order = require('../../models/Order.model');
const CustomerProfile = require('../../models/CustomerProfile.model');
const Role = require('../../models/Role.model');
const Restaurant = require('../../models/Restaurant.model');
const Branch = require('../../models/Branch.model');
const Subscription = require('../../models/Subscription.model');
const EmailOtp = require('../../models/EmailOtp.model');
const {
    isEmailConfigured,
    sendVerificationOtpEmail,
    sendLoginConfirmationEmail
} = require('../../services/email.service');
const https = require('https');
const crypto = require('crypto');

const CUSTOMER_ROLE_NAME = 'Customer';

const normalizeDigits = (value) => String(value || '').replace(/\D/g, '');
const normalizeEmail = (value) => String(value || '').trim().toLowerCase();

const mapUserResponse = (user, roleName) => ({
    _id: user._id,
    name: user.name,
    email: user.email || '',
    phone: user.phone || '',
    address: user.address || '',
    avatarUrl: user.avatarUrl || '',
    role: roleName,
    restaurantId: user.restaurantId,
    branchId: user.branchId
});

const resolveCustomerScope = async (requestedRestaurantId, requestedBranchId) => {
    let role = await Role.findOne({ name: CUSTOMER_ROLE_NAME });
    if (!role) {
        role = await Role.create({
            name: CUSTOMER_ROLE_NAME,
            isSystemRole: true,
            permissions: []
        });
    }

    let restaurant = null;
    if (requestedRestaurantId) {
        restaurant = await Restaurant.findOne({ _id: requestedRestaurantId, isActive: true });
    }
    if (!restaurant && process.env.DEFAULT_RESTAURANT_ID) {
        restaurant = await Restaurant.findOne({ _id: process.env.DEFAULT_RESTAURANT_ID, isActive: true });
    }
    if (!restaurant) {
        restaurant = await Restaurant.findOne({ isActive: true });
    }
    if (!restaurant) {
        restaurant = await Restaurant.findOne({});
    }
    if (!restaurant) {
        const error = new Error('Restaurant registration scope is not configured');
        error.statusCode = 503;
        throw error;
    }

    let branch = null;
    if (requestedBranchId) {
        branch = await Branch.findOne({ _id: requestedBranchId, restaurantId: restaurant._id, isActive: true });
    }
    if (!branch && process.env.DEFAULT_BRANCH_ID) {
        branch = await Branch.findOne({ _id: process.env.DEFAULT_BRANCH_ID, restaurantId: restaurant._id, isActive: true });
    }
    if (!branch) {
        branch = await Branch.findOne({ restaurantId: restaurant._id, isActive: true });
    }
    if (!branch) {
        branch = await Branch.findOne({ restaurantId: restaurant._id });
    }
    if (!branch) {
        const error = new Error('Restaurant branch is not configured');
        error.statusCode = 503;
        throw error;
    }

    return { role, restaurant, branch };
};

const fetchJson = (url, headers = {}) => new Promise((resolve, reject) => {
    const request = https.get(
        url,
        { headers },
        (response) => {
            let body = '';
            response.on('data', (chunk) => {
                body += chunk;
            });
            response.on('end', () => {
                try {
                    const payload = body ? JSON.parse(body) : {};
                    if ((response.statusCode || 500) >= 400) {
                        const message =
                            payload.error_description ||
                            payload.error ||
                            `Google request failed with status ${response.statusCode}`;
                        return reject(new Error(message));
                    }
                    return resolve(payload);
                } catch (error) {
                    return reject(error);
                }
            });
        }
    );

    request.on('error', reject);
});

const toBoolean = (value) => value === true || value === 'true';

const DEFAULT_GOOGLE_CLIENT_ID = '615599804583-q6jtnk80jb2rgnj31p8b0sbth68k3a8v.apps.googleusercontent.com';

const verifyGoogleCustomer = async ({ idToken, accessToken }) => {
    const allowedClientIds = new Set(
        [
            DEFAULT_GOOGLE_CLIENT_ID,
            ...String(process.env.GOOGLE_CLIENT_ID || '')
                .split(',')
                .map((v) => v.trim())
                .filter(Boolean)
        ]
    );
    let profile = null;
    let idTokenError = null;

    if (idToken) {
        try {
            const payload = await fetchJson(
                `https://oauth2.googleapis.com/tokeninfo?id_token=${encodeURIComponent(idToken)}`
            );
            const audMatches = allowedClientIds.has(String(payload.aud || '').trim());
            const azpMatches = allowedClientIds.has(String(payload.azp || '').trim());
            if (!audMatches && !azpMatches) {
                throw new Error('Google client ID does not match this app');
            }
            profile = {
                googleId: payload.sub,
                email: normalizeEmail(payload.email),
                name: String(payload.name || '').trim(),
                avatarUrl: String(payload.picture || '').trim(),
                emailVerified: toBoolean(payload.email_verified)
            };
        } catch (error) {
            idTokenError = error;
        }
    }

    if (!profile && accessToken) {
        const payload = await fetchJson(
            'https://www.googleapis.com/oauth2/v3/userinfo',
            { Authorization: `Bearer ${accessToken}` }
        );
        profile = {
            googleId: payload.sub,
            email: normalizeEmail(payload.email),
            name: String(payload.name || '').trim(),
            avatarUrl: String(payload.picture || '').trim(),
            emailVerified:
                toBoolean(payload.email_verified) ||
                payload.verified_email === true
        };
    }

    if (!profile) {
        throw idTokenError || new Error('Unable to verify Google account');
    }
    if (!profile.email || !profile.googleId) {
        throw new Error('Google account did not return a valid email identity');
    }
    if (!profile.emailVerified) {
        throw new Error('Google account email is not verified');
    }

    return profile;
};

exports.registerCustomer = async (req, res, next) => {
    try {
        const name = String(req.body.name || '').trim();
        const password = String(req.body.password || '');
        const digits = normalizeDigits(req.body.phone);
        const phone = digits.length > 10 ? digits.slice(-10) : digits;
        if (name.length < 2 || name.length > 80) return res.status(400).json({ success: false, message: 'Please provide a valid name' });
        if (!/^\d{10}$/.test(phone)) return res.status(400).json({ success: false, message: 'Please provide a valid 10-digit mobile number' });
        if (password.length < 6 || password.length > 72) return res.status(400).json({ success: false, message: 'Password must be between 6 and 72 characters' });
        const existing = await User.findOne({ phone: { $in: [phone, `+91${phone}`] } });
        if (existing) return res.status(409).json({ success: false, message: 'An account already exists with this mobile number' });

        const { role, restaurant, branch } = await resolveCustomerScope(req.body.restaurantId, req.body.branchId);

        const user = await User.create({
            name,
            phone,
            password,
            role: role._id,
            restaurantId: restaurant._id,
            branchId: branch._id,
            status: 'Active'
        });
        const token = user.getSignedJwtToken();
        res.status(201).json({
            success: true,
            token,
            data: mapUserResponse(user, role.name)
        });
    } catch (error) {
        if (error?.code === 11000) return res.status(409).json({ success: false, message: 'An account already exists with this mobile number' });
        if (error?.statusCode) {
            return res.status(error.statusCode).json({ success: false, message: error.message });
        }
        next(error);
    }
};


exports.registerRestaurantOwner = async (req, res, next) => {
    try {
        const ownerName = String(req.body.ownerName || req.body.name || '').trim();
        const restaurantName = String(req.body.restaurantName || '').trim();
        const phone = normalizeDigits(req.body.phone);
        const email = normalizeEmail(req.body.email);
        const password = String(req.body.password || '');
        const plan = String(req.body.plan || 'Basic').trim();
        const address = String(req.body.address || '').trim();
        const latitude = req.body.latitude === undefined ? null : Number(req.body.latitude);
        const longitude = req.body.longitude === undefined ? null : Number(req.body.longitude);
        const orderRadiusMeters = Number(req.body.orderRadiusMeters || 100);

        if (ownerName.length < 2) return res.status(400).json({ success: false, message: 'Owner name is required' });
        if (restaurantName.length < 2) return res.status(400).json({ success: false, message: 'Restaurant name is required' });
        if (!/^\d{10}$/.test(phone)) return res.status(400).json({ success: false, message: 'Please provide a valid 10-digit mobile number' });
        if (password.length < 6 || password.length > 72) return res.status(400).json({ success: false, message: 'Password must be between 6 and 72 characters' });

        const emailOtp = String(req.body.emailOtp || '').replace(/\D/g, '').trim();
        let emailVerified = false;
        if (email && emailOtp) {
            const otpHash = crypto.createHash('sha256').update(emailOtp).digest('hex');
            const otpRecord = await EmailOtp.findOne({ email, otpHash });
            if (!otpRecord || otpRecord.expiresAt <= new Date()) {
                return res.status(400).json({
                    success: false,
                    message: 'Invalid or expired email verification OTP.'
                });
            }
            await EmailOtp.deleteMany({ email });
            emailVerified = true;
        } else if (email && req.body.requireEmailOtp === true) {
            return res.status(400).json({
                success: false,
                message: '6-digit email verification OTP is required.'
            });
        }

        // Parallelize independent DB lookups for faster signup
        let [role, existingUser] = await Promise.all([
            Role.findOne({ name: 'Restaurant Admin', restaurantId: null }),
            User.findOne({ $or: [{ phone }, ...(email ? [{ email }] : [])] }).select('_id').lean()
        ]);
        if (existingUser) return res.status(409).json({ success: false, message: 'Owner account already exists' });
        if (!role) {
            role = await Role.create({
                name: 'Restaurant Admin',
                restaurantId: null,
                isSystemRole: true,
                permissions: []
            });
        }

        const now = new Date();
        const trialExpiresAt = new Date(now.getTime() + 30 * 24 * 60 * 60 * 1000);

        const restaurant = await Restaurant.create({
            name: restaurantName,
            ownerId: null,
            subscriptionPlan: plan || 'Pro',
            subscriptionStatus: 'Trial',
            subscriptionExpiresAt: trialExpiresAt,
            isActive: true,
            orderRadiusMeters,
            geoLocation: { latitude, longitude }
        });

        const branch = await Branch.create({
            restaurantId: restaurant._id,
            name: 'Main Branch',
            location: { address },
            contact: { phone, email }
        });

        const user = await User.create({
            name: ownerName,
            email: email || undefined,
            isEmailVerified: emailVerified,
            phone,
            password,
            role: role._id,
            restaurantId: restaurant._id,
            branchId: branch._id,
            status: 'Active'
        });

        restaurant.ownerId = user._id;
        const planPrices = { Basic: 999, Pro: 1999, Premium: 2999, Enterprise: 4999 };
        const [, subscription] = await Promise.all([
            restaurant.save(),
            Subscription.create({
                restaurantId: restaurant._id,
                plan: plan || 'Pro',
                status: 'Trial',
                amount: planPrices[plan] || planPrices.Pro,
                currency: 'INR',
                startsAt: now,
                expiresAt: trialExpiresAt
            })
        ]);

        const token = user.getSignedJwtToken();
        res.status(201).json({
            success: true,
            token,
            data: {
                user: mapUserResponse(user, role.name),
                restaurant,
                branch,
                subscription,
                nextStep: 'ACTIVE'
            }
        });
    } catch (error) {
        if (error?.code === 11000) return res.status(409).json({ success: false, message: 'Restaurant owner or branch already exists' });
        next(error);
    }
};
// @desc    Login user
// @route   POST /api/v1/auth/login
// @access  Public
exports.login = async (req, res, next) => {
    try {
        const { phone, password } = req.body;

        if (!phone || !password) {
            return res.status(400).json({ success: false, message: 'Please provide mobile number and password' });
        }

        const digits = normalizeDigits(phone);
        if (digits.length < 10 || digits.length > 12) {
            return res.status(400).json({ success: false, message: 'Please provide a valid mobile number' });
        }
        const localNumber = digits.length > 10 ? digits.slice(-10) : digits;
        const user = await User.findOne({ phone: { $in: [String(phone).trim(), localNumber, `+91${localNumber}`] } })
            .select('+password')
            .populate('role');
        if (!user) {
            return res.status(401).json({ success: false, message: 'Invalid credentials' });
        }

        if (user.status !== 'Active') {
            return res.status(403).json({ success: false, message: 'Account is not active' });
        }

        const isMatch = await user.matchPassword(password);
        if (!isMatch) {
            return res.status(401).json({ success: false, message: 'Invalid credentials' });
        }

        const token = user.getSignedJwtToken();
        let restaurant = user.restaurantId ? await Restaurant.findById(user.restaurantId) : null;
        if (restaurant && (!restaurant.subscriptionStatus || restaurant.subscriptionStatus === 'Pending Payment' || !restaurant.isActive)) {
            const now = new Date();
            restaurant.subscriptionStatus = 'Trial';
            restaurant.isActive = true;
            if (!restaurant.subscriptionExpiresAt || new Date(restaurant.subscriptionExpiresAt) < now) {
                restaurant.subscriptionExpiresAt = new Date(now.getTime() + 30 * 24 * 60 * 60 * 1000);
            }
            await restaurant.save();

            let sub = await Subscription.findOne({ restaurantId: restaurant._id });
            if (!sub) {
                await Subscription.create({
                    restaurantId: restaurant._id,
                    plan: restaurant.subscriptionPlan || 'Pro',
                    status: 'Trial',
                    amount: 1999,
                    currency: 'INR',
                    startsAt: now,
                    expiresAt: restaurant.subscriptionExpiresAt
                });
            } else if (sub.status === 'Pending Payment') {
                sub.status = 'Trial';
                sub.expiresAt = restaurant.subscriptionExpiresAt;
                await sub.save();
            }
        }
        const responseUser = {
            ...mapUserResponse(user, user.role.name),
            subscriptionStatus: restaurant?.subscriptionStatus || 'Trial',
            subscriptionPlan: restaurant?.subscriptionPlan || 'Pro',
            subscriptionExpiresAt: restaurant?.subscriptionExpiresAt || null,
            restaurantIsActive: restaurant ? restaurant.isActive === true : true
        };

        res.status(200).json({
            success: true,
            token,
            data: responseUser
        });
    } catch (error) {
        next(error);
    }
};

// @desc    Login or register customer via Google
// @route   POST /api/v1/auth/google/customer
// @access  Public
exports.googleCustomerAuth = async (req, res, next) => {
    try {
        const idToken = String(req.body.idToken || '').trim();
        const accessToken = String(req.body.accessToken || '').trim();
        if (!idToken && !accessToken) {
            return res.status(400).json({
                success: false,
                message: 'Google sign-in token is required'
            });
        }

        const verified = await verifyGoogleCustomer({ idToken, accessToken });
        const fallbackName = String(req.body.name || '').trim();
        const fallbackAvatar = String(req.body.photoUrl || '').trim();
        const fallbackEmail = normalizeEmail(req.body.email);
        const googleProfile = {
            googleId: verified.googleId,
            email: verified.email || fallbackEmail,
            name: verified.name || fallbackName || 'TasteHub Customer',
            avatarUrl: verified.avatarUrl || fallbackAvatar
        };

        if (!googleProfile.email) {
            return res.status(400).json({
                success: false,
                message: 'Google account email could not be resolved'
            });
        }

        // Only run extra email OTP when explicitly requested (Google already verifies email;
        // avoids blocking/timing out Google login when hosting blocks outbound SMTP ports).
        const emailOtp = String(req.body.emailOtp || '').replace(/\D/g, '').trim();
        if (req.body.requireEmailOtp === true) {
            if (!emailOtp) {
                const otp = String(crypto.randomInt(100000, 1000000));
                const otpHash = crypto.createHash('sha256').update(otp).digest('hex');
                const expiresAt = new Date(Date.now() + 10 * 60 * 1000);
                await EmailOtp.deleteMany({ email: googleProfile.email });
                await EmailOtp.create({ email: googleProfile.email, otpHash, expiresAt });
                await sendVerificationOtpEmail({
                    to: googleProfile.email,
                    name: googleProfile.name || googleProfile.email.split('@')[0],
                    otp
                });
                return res.status(200).json({
                    success: true,
                    otpRequired: true,
                    email: googleProfile.email,
                    message: `6-digit authentication code sent to ${googleProfile.email}.`
                });
            }
            const otpHash = crypto.createHash('sha256').update(emailOtp).digest('hex');
            const otpRecord = await EmailOtp.findOne({ email: googleProfile.email, otpHash });
            if (!otpRecord || otpRecord.expiresAt <= new Date()) {
                return res.status(400).json({
                    success: false,
                    message: 'Invalid or expired authentication code. Please try again.'
                });
            }
            await EmailOtp.deleteMany({ email: googleProfile.email });
        }

        let user = await User.findOne({
            $or: [{ googleId: googleProfile.googleId }, { email: googleProfile.email }]
        }).populate('role');

        if (user && user.role?.name !== CUSTOMER_ROLE_NAME) {
            return res.status(403).json({
                success: false,
                message: 'Google customer sign-in is only available for customer accounts'
            });
        }

        const { role, restaurant, branch } = await resolveCustomerScope(req.body.restaurantId, req.body.branchId);

        if (!user) {
            user = await User.create({
                name: googleProfile.name,
                email: googleProfile.email,
                avatarUrl: googleProfile.avatarUrl,
                googleId: googleProfile.googleId,
                authProvider: 'google',
                password: crypto.randomBytes(24).toString('hex'),
                role: role._id,
                restaurantId: restaurant._id,
                branchId: branch._id,
                status: 'Active'
            });
            user = await User.findById(user._id).populate('role');
        } else {
            user.name = googleProfile.name || user.name;
            user.email = googleProfile.email || user.email;
            user.avatarUrl = googleProfile.avatarUrl || user.avatarUrl || '';
            user.googleId = googleProfile.googleId;
            user.authProvider = 'google';
            user.role = user.role?._id || role._id;
            user.restaurantId = user.restaurantId || restaurant._id;
            user.branchId = user.branchId || branch._id;
            user.status = 'Active';
            await user.save();
            user = await User.findById(user._id).populate('role');
        }

        const token = user.getSignedJwtToken();
        return res.status(200).json({
            success: true,
            token,
            data: mapUserResponse(user, user.role?.name || CUSTOMER_ROLE_NAME)
        });
    } catch (error) {
        if (error?.statusCode) {
            return res.status(error.statusCode).json({
                success: false,
                message: error.message
            });
        }
        if (error?.code === 11000) {
            return res.status(409).json({
                success: false,
                message: 'A Google-linked customer account already exists'
            });
        }
        return res.status(401).json({
            success: false,
            message: error.message || 'Google sign-in failed'
        });
    }
};

// @desc    Login restaurant owner or staff via Google
// @route   POST /api/v1/auth/google/admin
// @access  Public
exports.googleAdminAuth = async (req, res, next) => {
    try {
        const idToken = String(req.body.idToken || '').trim();
        const accessToken = String(req.body.accessToken || '').trim();
        if (!idToken && !accessToken) {
            return res.status(400).json({
                success: false,
                message: 'Google sign-in token is required'
            });
        }

        const verified = await verifyGoogleCustomer({ idToken, accessToken });
        const fallbackEmail = normalizeEmail(req.body.email);
        const googleProfile = {
            googleId: verified.googleId,
            email: verified.email || fallbackEmail,
            name: verified.name || String(req.body.name || '').trim(),
            avatarUrl: verified.avatarUrl || String(req.body.photoUrl || '').trim()
        };

        if (!googleProfile.email) {
            return res.status(400).json({
                success: false,
                message: 'Google account email could not be resolved'
            });
        }

        // Only run extra email OTP when explicitly requested (Google already verifies email;
        // avoids blocking/timing out Google login when hosting blocks outbound SMTP ports).
        const emailOtp = String(req.body.emailOtp || '').replace(/\D/g, '').trim();
        if (req.body.requireEmailOtp === true) {
            if (!emailOtp) {
                const otp = String(crypto.randomInt(100000, 1000000));
                const otpHash = crypto.createHash('sha256').update(otp).digest('hex');
                const expiresAt = new Date(Date.now() + 10 * 60 * 1000);
                await EmailOtp.deleteMany({ email: googleProfile.email });
                await EmailOtp.create({ email: googleProfile.email, otpHash, expiresAt });
                await sendVerificationOtpEmail({
                    to: googleProfile.email,
                    name: googleProfile.name || googleProfile.email.split('@')[0],
                    otp
                });
                return res.status(200).json({
                    success: true,
                    otpRequired: true,
                    email: googleProfile.email,
                    message: `6-digit authentication code sent to ${googleProfile.email}.`
                });
            }
            const otpHash = crypto.createHash('sha256').update(emailOtp).digest('hex');
            const otpRecord = await EmailOtp.findOne({ email: googleProfile.email, otpHash });
            if (!otpRecord || otpRecord.expiresAt <= new Date()) {
                return res.status(400).json({
                    success: false,
                    message: 'Invalid or expired authentication code. Please try again.'
                });
            }
            await EmailOtp.deleteMany({ email: googleProfile.email });
        }

        let user = await User.findOne({
            $or: [{ googleId: googleProfile.googleId }, { email: googleProfile.email }]
        }).populate('role');

        let restaurant = null;
        if (!user) {
            let role = await Role.findOne({ name: 'Restaurant Admin' });
            if (!role) {
                role = await Role.create({
                    name: 'Restaurant Admin',
                    restaurantId: null,
                    isSystemRole: true,
                    permissions: []
                });
            }

            const ownerName = googleProfile.name || googleProfile.email.split('@')[0] || 'Restaurant Owner';
            const now = new Date();
            const trialExpiresAt = new Date(now.getTime() + 30 * 24 * 60 * 60 * 1000);

            restaurant = await Restaurant.create({
                name: `${ownerName}'s Restaurant`,
                ownerId: null,
                subscriptionPlan: 'Pro',
                subscriptionStatus: 'Trial',
                subscriptionExpiresAt: trialExpiresAt,
                isActive: true,
                orderRadiusMeters: 100
            });

            const branch = await Branch.create({
                restaurantId: restaurant._id,
                name: 'Main Branch',
                location: { address: '' },
                contact: { email: googleProfile.email }
            });

            user = await User.create({
                name: ownerName,
                email: googleProfile.email,
                avatarUrl: googleProfile.avatarUrl,
                googleId: googleProfile.googleId,
                authProvider: 'google',
                password: crypto.randomBytes(24).toString('hex'),
                role: role._id,
                restaurantId: restaurant._id,
                branchId: branch._id,
                status: 'Active'
            });

            restaurant.ownerId = user._id;
            await restaurant.save();

            await Subscription.create({
                restaurantId: restaurant._id,
                plan: 'Pro',
                status: 'Trial',
                amount: 1999,
                currency: 'INR',
                startsAt: now,
                expiresAt: trialExpiresAt
            });

            user = await User.findById(user._id).populate('role');
            sendLoginConfirmationEmail({
                to: googleProfile.email,
                name: ownerName,
                restaurantName: restaurant.name,
                provider: 'Google',
                isNewAccount: true
            });
        } else {
            if (user.role?.name === CUSTOMER_ROLE_NAME) {
                return res.status(403).json({
                    success: false,
                    message: 'This Google email is registered as a customer account, not a restaurant staff/owner account.'
                });
            }

            if (user.status !== 'Active') {
                return res.status(403).json({
                    success: false,
                    message: 'Account is not active'
                });
            }

            let needsSave = false;
            if (!user.googleId) {
                user.googleId = googleProfile.googleId;
                needsSave = true;
            }
            if (!user.isEmailVerified) {
                user.isEmailVerified = true;
                needsSave = true;
            }
            if (googleProfile.avatarUrl && !user.avatarUrl) {
                user.avatarUrl = googleProfile.avatarUrl;
                needsSave = true;
            }
            if (needsSave) {
                await user.save();
            }
            restaurant = user.restaurantId ? await Restaurant.findById(user.restaurantId) : null;
            sendLoginConfirmationEmail({
                to: googleProfile.email,
                name: user.name,
                restaurantName: restaurant?.name || 'Your Restaurant',
                provider: 'Google',
                isNewAccount: false
            });
        }

        const token = user.getSignedJwtToken();
        if (restaurant && (!restaurant.subscriptionStatus || restaurant.subscriptionStatus === 'Pending Payment' || !restaurant.isActive)) {
            const now = new Date();
            restaurant.subscriptionStatus = 'Trial';
            restaurant.isActive = true;
            if (!restaurant.subscriptionExpiresAt || new Date(restaurant.subscriptionExpiresAt) < now) {
                restaurant.subscriptionExpiresAt = new Date(now.getTime() + 30 * 24 * 60 * 60 * 1000);
            }
            await restaurant.save();
        }

        const responseUser = {
            ...mapUserResponse(user, user.role?.name || 'Restaurant Admin'),
            subscriptionStatus: restaurant?.subscriptionStatus || 'Trial',
            subscriptionPlan: restaurant?.subscriptionPlan || 'Pro',
            subscriptionExpiresAt: restaurant?.subscriptionExpiresAt || null,
            restaurantIsActive: restaurant ? restaurant.isActive === true : true
        };

        return res.status(200).json({
            success: true,
            token,
            data: responseUser
        });
    } catch (error) {
        if (error?.statusCode) {
            return res.status(error.statusCode).json({
                success: false,
                message: error.message
            });
        }
        return res.status(400).json({
            success: false,
            message: error.message || 'Google sign-in failed'
        });
    }
};

// @desc    Send 6-digit email verification / login OTP
// @route   POST /api/v1/auth/email/send-otp
// @access  Public
exports.sendEmailOtp = async (req, res, next) => {
    try {
        const email = normalizeEmail(req.body.email);
        if (!email || !/^\S+@\S+\.\S+$/.test(email)) {
            return res.status(400).json({
                success: false,
                message: 'Please enter a valid email address.'
            });
        }

        const existingUser = await User.findOne({ email }).lean();
        const otp = String(crypto.randomInt(100000, 1000000));
        const otpHash = crypto.createHash('sha256').update(otp).digest('hex');
        const expiresAt = new Date(Date.now() + 10 * 60 * 1000);

        await EmailOtp.deleteMany({ email });
        await EmailOtp.create({ email, otpHash, expiresAt });

        await sendVerificationOtpEmail({
            to: email,
            name: existingUser?.name || email.split('@')[0],
            otp
        });

        return res.status(200).json({
            success: true,
            message: `Verification OTP sent to ${email}. Valid for 10 minutes.`
        });
    } catch (error) {
        if (error?.statusCode) {
            return res.status(error.statusCode).json({
                success: false,
                message: error.message
            });
        }
        return res.status(500).json({
            success: false,
            message: error.message || 'Failed to send verification email.'
        });
    }
};

// @desc    Verify 6-digit email OTP and sign in / auto-register restaurant workspace
// @route   POST /api/v1/auth/email/verify-otp
// @access  Public
exports.verifyEmailOtp = async (req, res, next) => {
    try {
        const email = normalizeEmail(req.body.email);
        const otp = String(req.body.otp || '').replace(/\D/g, '').trim();
        if (!email || otp.length !== 6) {
            return res.status(400).json({
                success: false,
                message: 'Please enter a valid email and 6-digit OTP.'
            });
        }

        const otpHash = crypto.createHash('sha256').update(otp).digest('hex');
        const record = await EmailOtp.findOne({ email, otpHash });
        if (!record || record.expiresAt <= new Date()) {
            return res.status(400).json({
                success: false,
                message: 'Invalid or expired OTP. Please request a new code.'
            });
        }

        await EmailOtp.deleteMany({ email });

        let user = await User.findOne({ email }).populate('role');
        let restaurant = null;
        let isNewAccount = false;

        if (!user) {
            isNewAccount = true;
            let role = await Role.findOne({ name: 'Restaurant Admin' });
            if (!role) {
                role = await Role.create({
                    name: 'Restaurant Admin',
                    restaurantId: null,
                    isSystemRole: true,
                    permissions: []
                });
            }

            const ownerName =
                String(req.body.name || '').trim() ||
                email.split('@')[0] ||
                'Restaurant Owner';
            const now = new Date();
            const trialExpiresAt = new Date(now.getTime() + 30 * 24 * 60 * 60 * 1000);

            restaurant = await Restaurant.create({
                name: `${ownerName}'s Restaurant`,
                ownerId: null,
                subscriptionPlan: 'Pro',
                subscriptionStatus: 'Trial',
                subscriptionExpiresAt: trialExpiresAt,
                isActive: true,
                orderRadiusMeters: 100
            });

            const branch = await Branch.create({
                restaurantId: restaurant._id,
                name: 'Main Branch',
                location: { address: '' },
                contact: { email }
            });

            user = await User.create({
                name: ownerName,
                email,
                authProvider: 'email_otp',
                isEmailVerified: true,
                password: crypto.randomBytes(24).toString('hex'),
                role: role._id,
                restaurantId: restaurant._id,
                branchId: branch._id,
                status: 'Active'
            });

            restaurant.ownerId = user._id;
            await restaurant.save();

            await Subscription.create({
                restaurantId: restaurant._id,
                plan: 'Pro',
                status: 'Trial',
                amount: 1999,
                currency: 'INR',
                startsAt: now,
                expiresAt: trialExpiresAt
            });

            user = await User.findById(user._id).populate('role');
        } else {
            if (user.role?.name === CUSTOMER_ROLE_NAME) {
                return res.status(403).json({
                    success: false,
                    message: 'This email is registered as a customer account, not a restaurant staff/owner account.'
                });
            }
            if (user.status !== 'Active') {
                return res.status(403).json({
                    success: false,
                    message: 'Account is not active'
                });
            }
            if (!user.isEmailVerified) {
                user.isEmailVerified = true;
                await user.save();
            }
            restaurant = user.restaurantId ? await Restaurant.findById(user.restaurantId) : null;
        }

        sendLoginConfirmationEmail({
            to: email,
            name: user.name,
            restaurantName: restaurant?.name || 'Your Restaurant',
            provider: 'Email OTP',
            isNewAccount
        });

        const token = user.getSignedJwtToken();
        const responseUser = {
            ...mapUserResponse(user, user.role?.name || 'Restaurant Admin'),
            isEmailVerified: true,
            subscriptionStatus: restaurant?.subscriptionStatus || 'Trial',
            subscriptionPlan: restaurant?.subscriptionPlan || 'Pro',
            subscriptionExpiresAt: restaurant?.subscriptionExpiresAt || null,
            restaurantIsActive: restaurant ? restaurant.isActive === true : true
        };

        return res.status(200).json({
            success: true,
            token,
            data: responseUser
        });
    } catch (error) {
        return res.status(500).json({
            success: false,
            message: error.message || 'Email OTP verification failed.'
        });
    }
};

// @desc    Get current logged in user
// @route   GET /api/v1/auth/me
// @access  Private
exports.getMe = async (req, res, next) => {
    try {
        const user = await User.findById(req.user.id).populate('role');
        const recentOrders = await Order.find({ userId: req.user.id })
            .sort({ createdAt: -1 })
            .limit(5)
            .lean();
        res.status(200).json({
            success: true,
            data: {
                ...user.toObject(),
                recentOrders
            }
        });
    } catch (error) {
        next(error);
    }
};

// @desc    Update current logged in user profile
// @route   PATCH /api/v1/auth/me
// @access  Private
exports.updateMe = async (req, res, next) => {
    try {
        const allowedFields = ['name', 'email', 'phone', 'address', 'avatarUrl', 'savedCards'];
        const updates = {};

        for (const field of allowedFields) {
            if (req.body[field] !== undefined) {
                updates[field] = req.body[field];
            }
        }

        if (updates.email !== undefined) {
            updates.email = normalizeEmail(updates.email) || undefined;
        }

        if (updates.phone !== undefined) {
            const digits = normalizeDigits(updates.phone);
            if (digits && !/^\d{10}$/.test(digits)) {
                return res.status(400).json({
                    success: false,
                    message: 'Please provide a valid 10-digit mobile number'
                });
            }
            updates.phone = digits || undefined;
        }

        const user = await User.findByIdAndUpdate(req.user.id, updates, {
            new: true,
            runValidators: true
        }).populate('role');

        res.status(200).json({
            success: true,
            data: user
        });
    } catch (error) {
        next(error);
    }
};

// @desc    Get demo profile
// @route   GET /api/v1/auth/demo-profile/:demoKey
// @access  Public (demo app flow)
exports.getDemoProfile = async (req, res, next) => {
    try {
        const demoKey = (req.params.demoKey || '').trim();
        if (!demoKey) {
            return res.status(400).json({
                success: false,
                message: 'Demo profile key is required'
            });
        }

        const profile = await CustomerProfile.findOne({ demoKey }).lean();

        res.status(200).json({
            success: true,
            data: profile || null
        });
    } catch (error) {
        next(error);
    }
};

// @desc    Create or update demo profile
// @route   PATCH /api/v1/auth/demo-profile/:demoKey
// @access  Public (demo app flow)
exports.updateDemoProfile = async (req, res, next) => {
    try {
        const demoKey = (req.params.demoKey || '').trim();
        if (!demoKey) {
            return res.status(400).json({
                success: false,
                message: 'Demo profile key is required'
            });
        }

        const allowedFields = ['name', 'email', 'phone', 'address', 'savedCards'];
        const updates = {};

        for (const field of allowedFields) {
            if (req.body[field] !== undefined) {
                updates[field] = req.body[field];
            }
        }

        if (!updates.name || !String(updates.name).trim()) {
            return res.status(400).json({
                success: false,
                message: 'Name is required'
            });
        }

        const profile = await CustomerProfile.findOneAndUpdate(
            { demoKey },
            { $set: updates, $setOnInsert: { demoKey } },
            {
                upsert: true,
                new: true,
                runValidators: true
            }
        ).lean();

        res.status(200).json({
            success: true,
            data: profile
        });
    } catch (error) {
        next(error);
    }
};


exports.forgotPassword = async (req, res, next) => {
    try {
        const rawPhone = normalizeDigits(req.body.phone);
        const phone = rawPhone.length > 10 ? rawPhone.slice(-10) : rawPhone;
        const email = normalizeEmail(req.body.email);

        if (!phone && !email) {
            return res.status(400).json({ success: false, message: 'Please provide registered phone or email' });
        }

        const query = phone ? { phone: { $in: [phone, `+91${phone}`] } } : { email };
        const user = await User.findOne(query).select('+resetPasswordOtp +resetPasswordExpires');
        if (!user) {
            return res.status(404).json({ success: false, message: 'No account found with this credential' });
        }

        const otp = Math.floor(100000 + Math.random() * 900000).toString();
        const hashedOtp = crypto.createHash('sha256').update(otp).digest('hex');

        user.resetPasswordOtp = hashedOtp;
        user.resetPasswordExpires = new Date(Date.now() + 10 * 60 * 1000); // 10 minutes
        await user.save({ validateBeforeSave: false });

        const { sendOtp } = require('../../services/notification.service');
        await sendOtp(user.phone || phone, otp);

        res.status(200).json({
            success: true,
            message: 'OTP has been sent to your registered number/email',
            devOtp: process.env.NODE_ENV !== 'production' ? otp : undefined
        });
    } catch (error) { next(error); }
};

exports.resetPassword = async (req, res, next) => {
    try {
        const rawPhone = normalizeDigits(req.body.phone);
        const phone = rawPhone.length > 10 ? rawPhone.slice(-10) : rawPhone;
        const email = normalizeEmail(req.body.email);
        const otp = String(req.body.otp || '').trim();
        const newPassword = String(req.body.newPassword || req.body.password || '');

        if (!otp || otp.length !== 6) {
            return res.status(400).json({ success: false, message: 'Please provide a valid 6-digit OTP' });
        }
        if (newPassword.length < 6 || newPassword.length > 72) {
            return res.status(400).json({ success: false, message: 'Password must be between 6 and 72 characters' });
        }

        const hashedOtp = crypto.createHash('sha256').update(otp).digest('hex');
        const query = {
            ...(phone ? { phone: { $in: [phone, `+91${phone}`] } } : { email }),
            resetPasswordOtp: hashedOtp,
            resetPasswordExpires: { $gt: new Date() }
        };

        const user = await User.findOne(query).select('+resetPasswordOtp +resetPasswordExpires +password').populate('role');
        if (!user) {
            return res.status(400).json({ success: false, message: 'Invalid or expired OTP' });
        }

        user.password = newPassword;
        user.resetPasswordOtp = undefined;
        user.resetPasswordExpires = undefined;
        await user.save();

        const token = user.getSignedJwtToken();
        res.status(200).json({
            success: true,
            message: 'Password reset successfully',
            token,
            data: mapUserResponse(user, user.role?.name || 'User')
        });
    } catch (error) { next(error); }
};

exports.verifyOtp = async (req, res, next) => {
    try {
        const rawPhone = normalizeDigits(req.body.phone);
        const phone = rawPhone.length > 10 ? rawPhone.slice(-10) : rawPhone;
        const otp = String(req.body.otp || '').trim();

        if (!otp || otp.length !== 6) {
            return res.status(400).json({ success: false, message: 'Please provide a valid 6-digit OTP' });
        }

        const hashedOtp = crypto.createHash('sha256').update(otp).digest('hex');
        const user = await User.findOne({
            phone: { $in: [phone, `+91${phone}`] },
            resetPasswordOtp: hashedOtp,
            resetPasswordExpires: { $gt: new Date() }
        });

        if (!user) {
            return res.status(400).json({ success: false, message: 'Invalid or expired OTP' });
        }

        user.phoneVerified = true;
        await user.save({ validateBeforeSave: false });

        res.status(200).json({ success: true, message: 'Phone number verified successfully' });
    } catch (error) { next(error); }
};

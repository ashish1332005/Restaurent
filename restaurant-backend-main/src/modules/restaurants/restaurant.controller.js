const Restaurant = require('../../models/Restaurant.model');
const Branch = require('../../models/Branch.model');
const { assertRestaurantAccess, assertBranchAccess, isSuperAdmin } = require('../../utils/access-scope');

exports.createRestaurant = async (req, res, next) => {
    try {
        const restaurant = await Restaurant.create({
            name: req.body.name,
            logo: req.body.logo,
            ownerId: req.user.id,
            subscriptionPlan: req.body.subscriptionPlan,
            subscriptionStatus: req.body.subscriptionStatus,
            subscriptionExpiresAt: req.body.subscriptionExpiresAt,
            orderRadiusMeters: req.body.orderRadiusMeters,
            geoLocation: req.body.geoLocation,
            menuBranding: req.body.menuBranding,
            settings: req.body.settings,
            isActive: req.body.isActive
        });
        res.status(201).json({ success: true, data: restaurant });
    } catch (error) {
        next(error);
    }
};

exports.getRestaurants = async (req, res, next) => {
    try {
        const query = isSuperAdmin(req.user) ? {} : { _id: req.user.restaurantId };
        const restaurants = await Restaurant.find(query);
        res.status(200).json({ success: true, count: restaurants.length, data: restaurants });
    } catch (error) {
        next(error);
    }
};

exports.createBranch = async (req, res, next) => {
    try {
        const restaurant = await assertRestaurantAccess(req.user, req.params.restaurantId);
        const branch = await Branch.create({
            restaurantId: restaurant._id,
            name: req.body.name,
            location: req.body.location,
            contact: req.body.contact,
            timezone: req.body.timezone,
            isActive: req.body.isActive
        });
        res.status(201).json({ success: true, data: branch });
    } catch (error) {
        next(error);
    }
};

exports.getBranches = async (req, res, next) => {
    try {
        const restaurant = await assertRestaurantAccess(req.user, req.params.restaurantId);
        const query = { restaurantId: restaurant._id };
        const roleName = req.user.role?.name;
        if (req.user.branchId && !isSuperAdmin(req.user) && roleName !== 'Restaurant Admin') query._id = req.user.branchId;
        const branches = await Branch.find(query);
        res.status(200).json({ success: true, count: branches.length, data: branches });
    } catch (error) {
        next(error);
    }
};
exports.updateRestaurantSettings = async (req, res, next) => {
    try {
        const restaurant = await assertRestaurantAccess(req.user, req.params.restaurantId);
        const updates = {};
        if (req.body.name !== undefined) {
            const name = String(req.body.name).trim();
            if (name.length < 2 || name.length > 120) return res.status(400).json({ success:false, message:'Invalid restaurant name' });
            updates.name = name;
        }
        if (req.body.logo !== undefined) updates.logo = String(req.body.logo).trim().slice(0,500);
        if (req.body.orderRadiusMeters !== undefined && req.body.orderRadiusMeters !== null && req.body.orderRadiusMeters !== '') {
            const radius = Number(req.body.orderRadiusMeters);
            if (!Number.isFinite(radius) || radius < 10 || radius > 5000) return res.status(400).json({ success:false, message:'Order radius must be between 10 and 5000 metres' });
            updates.orderRadiusMeters = radius;
        }
        if (req.body.geoLocation !== undefined) {
            const rawLat = req.body.geoLocation?.latitude;
            const rawLng = req.body.geoLocation?.longitude;
            const isClearing = (rawLat === null || rawLat === undefined || rawLat === '') && (rawLng === null || rawLng === undefined || rawLng === '');
            if (isClearing) {
                updates.geoLocation = { latitude: null, longitude: null };
            } else {
                const latitude = Number(rawLat), longitude = Number(rawLng);
                if (!Number.isFinite(latitude) || latitude < -90 || latitude > 90 || !Number.isFinite(longitude) || longitude < -180 || longitude > 180) {
                    return res.status(400).json({ success:false, message:'Invalid restaurant coordinates' });
                }
                updates.geoLocation = { latitude, longitude };
            }
        }
        if (req.body.settings !== undefined) {
            const currency = String(req.body.settings?.currency || restaurant.settings?.currency || 'INR').trim().toUpperCase();
            const taxRate = Number(req.body.settings?.taxRate ?? restaurant.settings?.taxRate ?? 0);
            if (!/^[A-Z]{3}$/.test(currency) || !Number.isFinite(taxRate) || taxRate < 0 || taxRate > 100) return res.status(400).json({ success:false, message:'Invalid currency or tax rate' });
            updates.settings = { ...restaurant.settings?.toObject?.(), currency, taxRate, theme:'light' };
        }
        if (req.body.menuBranding !== undefined) {
            const color = /^#[0-9A-Fa-f]{6}$/;
            const branding = req.body.menuBranding || {};
            for (const key of ['primaryColor','secondaryColor','accentColor']) if (branding[key] !== undefined && !color.test(String(branding[key]))) return res.status(400).json({ success:false, message:`Invalid ${key}` });
            const allowedHeaderStyles = ['dark', 'brand', 'light'];
            const allowedLayouts = ['list', 'grid', 'compact'];
            const headerStyle = allowedHeaderStyles.includes(branding.headerStyle) ? branding.headerStyle : (restaurant.menuBranding?.headerStyle || 'dark');
            const menuLayout = allowedLayouts.includes(branding.menuLayout) ? branding.menuLayout : (restaurant.menuBranding?.menuLayout || 'list');
            updates.menuBranding = {
                ...restaurant.menuBranding?.toObject?.(),
                ...branding,
                headerStyle,
                menuLayout,
                showLogo: branding.showLogo !== undefined ? Boolean(branding.showLogo) : (restaurant.menuBranding?.showLogo ?? true),
                showImages: branding.showImages !== undefined ? Boolean(branding.showImages) : (restaurant.menuBranding?.showImages ?? true),
                menuHeaderText: String(branding.menuHeaderText ?? restaurant.menuBranding?.menuHeaderText ?? '').trim().slice(0, 120)
            };
        }
        const updated = await Restaurant.findByIdAndUpdate(restaurant._id, updates, { returnDocument:'after', runValidators:true });
        res.json({ success:true, data:updated });
    } catch(error){ next(error); }
};

exports.updateBranchSettings = async (req, res, next) => {
    try {
        const branch = await assertBranchAccess(req.user, req.params.branchId);
        const updates = {};
        if (req.body.name !== undefined) { const name=String(req.body.name).trim(); if(name.length<2||name.length>120)return res.status(400).json({success:false,message:'Invalid branch name'}); updates.name=name; }
        if (req.body.location !== undefined) updates.location = { address:String(req.body.location?.address||'').trim().slice(0,200), city:String(req.body.location?.city||'').trim().slice(0,80), state:String(req.body.location?.state||'').trim().slice(0,80), zipcode:String(req.body.location?.zipcode||'').trim().slice(0,20), country:String(req.body.location?.country||'').trim().slice(0,80) };
        if (req.body.contact !== undefined) updates.contact = { phone:String(req.body.contact?.phone||'').replace(/[^0-9+]/g,'').slice(0,16), email:String(req.body.contact?.email||'').trim().toLowerCase().slice(0,120) };
        if (req.body.timezone !== undefined) { const timezone=String(req.body.timezone).trim(); try { Intl.DateTimeFormat('en-US',{timeZone:timezone}); } catch(_){ return res.status(400).json({success:false,message:'Invalid timezone'}); } updates.timezone=timezone; }
        if (req.body.upiId !== undefined) updates.upiId = String(req.body.upiId || '').trim().slice(0, 120);
        if (req.body.upiPayeeName !== undefined) updates.upiPayeeName = String(req.body.upiPayeeName || '').trim().slice(0, 120);
        if (req.body.upiQrImageUrl !== undefined) updates.upiQrImageUrl = String(req.body.upiQrImageUrl || '').trim().slice(0, 500);
        if (req.body.wifiPassword !== undefined) updates.wifiPassword = String(req.body.wifiPassword || '').trim().slice(0, 100);
        if (req.body.googleReviewUrl !== undefined) updates.googleReviewUrl = String(req.body.googleReviewUrl || '').trim().slice(0, 300);
        if (req.body.gstNumber !== undefined) updates.gstNumber = String(req.body.gstNumber || '').trim().slice(0, 40);
        if (req.body.fssaiNumber !== undefined) updates.fssaiNumber = String(req.body.fssaiNumber || '').trim().slice(0, 40);
        if (req.body.invoiceHeader !== undefined) updates.invoiceHeader = String(req.body.invoiceHeader || '').trim().slice(0, 140);
        if (req.body.invoiceFooter !== undefined) updates.invoiceFooter = String(req.body.invoiceFooter || '').trim().slice(0, 200);
        if (req.body.monthlyFixedCost !== undefined && Number.isFinite(Number(req.body.monthlyFixedCost)) && Number(req.body.monthlyFixedCost) >= 0) {
            updates.monthlyFixedCost = Math.round(Number(req.body.monthlyFixedCost) * 100) / 100;
        }
        const updated = await Branch.findByIdAndUpdate(branch._id, updates, { returnDocument:'after', runValidators:true });
        res.json({ success:true, data:updated });
    } catch(error){ next(error); }
};


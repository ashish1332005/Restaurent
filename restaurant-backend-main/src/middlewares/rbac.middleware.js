const authorize = (...roles) => {
    return (req, res, next) => {
        if (!req.user || !req.user.role) {
            return res.status(403).json({ success: false, message: 'User role not found' });
        }
        
        if (!roles.includes(req.user.role.name)) {
            return res.status(403).json({ 
                success: false, 
                message: `User role ${req.user.role.name} is not authorized to access this route` 
            });
        }
        next();
    };
};

const hasPermission = (user, permissionKey, defaultAllowed = true) => {
    const roleName = user?.role?.name;
    if (roleName === 'Super Admin' || roleName === 'Restaurant Admin') return true;
    const perms = user?.permissions;
    if (!perms || typeof perms[permissionKey] !== 'boolean') return defaultAllowed;
    return perms[permissionKey];
};

const requirePermission = (permissionKey, defaultAllowed = true) => {
    return (req, res, next) => {
        if (!hasPermission(req.user, permissionKey, defaultAllowed)) {
            return res.status(403).json({
                success: false,
                message: `Permission denied: ${permissionKey} is disabled for your account`
            });
        }
        next();
    };
};

module.exports = { authorize, hasPermission, requirePermission };

const express = require('express');
const router = express.Router();
const authController = require('../controllers/authController');
const authMiddleware = require('../middleware/authMiddleware');

router.post('/register', authController.register);
router.post('/login', authController.login);
router.post('/refresh', authController.refresh);
router.post('/logout', authController.logout);
router.post('/child-logout/request', authMiddleware, authController.requestChildLogout);
router.post('/child-logout/approve', authMiddleware, authController.approveChildLogout);
router.post('/child-logout/authorize', authMiddleware, authController.authorizeChildLogout);
router.post('/parent-verify', authMiddleware, authController.verifyParentPassword);
router.get('/me', authMiddleware, authController.getProfile);

module.exports = router;

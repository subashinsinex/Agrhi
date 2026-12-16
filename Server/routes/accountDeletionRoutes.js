const express = require('express');
const deletion = require('../services/accountDeletionServices');
const jwtChecker = require('../middleware/jwtChecker');
const adminChecker = require('../middleware/adminChecker');
const email = require('../utils/emailSender');

function respond(operation, status = 200) {
  return async (req, res) => {
    res.set('Cache-Control', 'no-store');
    try {
      const result = await operation(req);
      return res.status(status).json(result);
    } catch (error) {
      return res.status(error.status || 500).json({
        success: false,
        message: error.status ? error.message : 'Account deletion is temporarily unavailable',
      });
    }
  };
}

function context(req, purpose) {
  const { email: address, otp, verificationToken, confirmed } = req.body || {};
  return {
    purpose, userId: req.user_id, email: address, otp, grant: verificationToken,
    accepted: confirmed, session: purpose === 'app' ? req.get('Authorization') : undefined,
    // A deployment edge can apply a more precise trusted-proxy policy.
    ip: req.socket.remoteAddress,
    deliver: (to, code) => email.sendAccountDeletionVerificationEmail(to, code),
  };
}

const initiatePublic = respond(req => deletion.start(context(req, 'web')), 202);
const router = express.Router();
router.post(['/send-otp','/resend-otp'], jwtChecker, respond(req => deletion.start(context(req, 'app'))));
router.post('/verify-otp', jwtChecker, respond(req => deletion.verify(context(req, 'app'))));
router.post('/request', jwtChecker, respond(req => deletion.confirm(context(req, 'app')), 202));
router.post('/public/verify', respond(req => deletion.verify(context(req, 'web'))));
router.post('/public/confirm', respond(req => deletion.confirm(context(req, 'web')), 202));
router.post('/status', respond(req => deletion.receiptOperation(req.body?.receipt)));
router.post('/cancel', respond(req => deletion.receiptOperation(req.body?.receipt, true)));
router.get('/admin/queue', jwtChecker, adminChecker, respond(() => deletion.operationalQueue()));
router.post('/admin/queue/:id/retry', jwtChecker, adminChecker, respond(req => deletion.retry(req.params.id, req.user_id), 202));

module.exports = { router, initiatePublic, respond };

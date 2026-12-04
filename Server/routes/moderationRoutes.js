const express = require('express');
const router = express.Router();
const jwtChecker = require('../middleware/jwtChecker');
const adminChecker = require('../middleware/adminChecker');
const moderation = require('../services/moderationServices');
const userSafety = require('../services/userSafetyServices');
const feedbackServices = require('../services/feedbackServices');
const logger = require('../utils/logger');

router.get('/my-content',jwtChecker,async(req,res)=>{
  try {res.json({success:true,items:await moderation.getOwnerReportedContent(req.user_id)});}
  catch(e){res.status(500).json({success:false,message:'Unable to load your reported content'});}
});

router.post('/my-content/:id/contact',jwtChecker,async(req,res)=>{
  try {
    if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(req.params.id))
      return res.status(400).json({success:false,message:'Invalid reported content reference'});
    const item=await moderation.getOwnerReportedItem(req.params.id,req.user_id);
    if(!item) return res.status(404).json({success:false,message:'Reported content not found'});
    const message=String(req.body.message||'').trim();
    if(message.length<10||message.length>2000) return res.status(400).json({success:false,message:'Message must be between 10 and 2000 characters'});
    const feedback=await feedbackServices.addFeedback({user_id:req.user_id,message:`Moderation review request\nContent type: ${item.content_type}\nContent ID: ${item.content_id}\n\n${message}`,isproblem:true});
    res.status(201).json({success:true,feedback_id:feedback.id,message:'Request sent to AGRHI support'});
  } catch(e){
    logger.error('POST /moderation/my-content/:id/contact failed', { user_id:req.user_id, error:e });
    res.status(500).json({success:false,message:'Unable to send your request'});
  }
});

router.post('/reports',jwtChecker,async(req,res)=>{
  try {
    if (req.body?.content_type === 'user') {
      res.set('Cache-Control', 'private, no-store');
      return res.status(201).json({ success: true, ...await userSafety.submitReport(req.user_id, req.body) });
    }
    const result=await moderation.submitReport({reporterId:req.user_id,contentType:req.body.content_type,contentId:req.body.content_id,reason:req.body.reason,description:req.body.description});
    res.status(201).json({success:true,...result});
  } catch(e){res.status(e.status||500).json({success:false,message:e.status?e.message:'Unable to submit report'});}
});

router.get('/admin/reports',jwtChecker,adminChecker,async(req,res)=>{
  if (req.query.content_type === 'user') return accountResponse(res, () => userSafety.listCases(req.query, req.user_id));
  try {const reports=await moderation.listReports({status:req.query.status,priority:req.query.priority,limit:req.query.limit,offset:req.query.offset});res.json({success:true,reports});}
  catch(e){res.status(500).json({success:false,message:'Unable to load reports'});}
});

async function accountResponse(res, operation, status = 200) {
  res.set('Cache-Control', 'private, no-store');
  try {
    const result = await operation();
    if (status === 204) return res.sendStatus(204);
    return res.status(status).json({ success: true, ...result });
  } catch (error) {
    return res.status(error.status || 500).json({
      success: false,
      message: error.status ? error.message : 'Unable to complete this request',
    });
  }
}

router.get('/blocks', jwtChecker, (req, res) =>
  accountResponse(res, () => userSafety.listBlocks(req.user_id, req.query)));
router.put('/blocks/:userId', jwtChecker, (req, res) =>
  accountResponse(res, () => userSafety.block(req.user_id, req.params.userId, req.body || {}), 204));
router.delete('/blocks/:userId', jwtChecker, (req, res) =>
  accountResponse(res, () => userSafety.unblock(req.user_id, req.params.userId), 204));
router.get('/my-notices', jwtChecker, (req, res) =>
  accountResponse(res, () => userSafety.notices(req.user_id, req.query)));
router.put('/my-notices/:id/read', jwtChecker, (req, res) =>
  accountResponse(res, () => userSafety.readNotice(req.user_id, req.params.id), 204));
router.get('/admin/user-cases/:id/history', jwtChecker, adminChecker, (req, res) =>
  accountResponse(res, () => userSafety.history(req.params.id, req.query)));
router.get('/admin/user-cases/:id/reports', jwtChecker, adminChecker, (req, res) =>
  accountResponse(res, () => userSafety.caseReports(req.params.id, req.query)));
router.post('/admin/user-cases/:id/actions', jwtChecker, adminChecker, (req, res) =>
  accountResponse(res, async () => ({ item: await userSafety.action(req.user_id, req.params.id, req.body || {}) })));

router.get('/admin/reports/:id/history',jwtChecker,adminChecker,async(req,res)=>{
  try {res.json({success:true,history:await moderation.getHistory(req.params.id)});}
  catch(e){res.status(e.status||500).json({success:false,message:e.status?e.message:'Unable to load moderation history'});}
});

router.post('/admin/reports/:id/actions',jwtChecker,adminChecker,async(req,res)=>{
  try {const item=await moderation.takeAction({moderationId:req.params.id,adminId:req.user_id,action:req.body.action,remarks:req.body.remarks});res.json({success:true,item});}
  catch(e){res.status(e.status||500).json({success:false,message:e.status?e.message:'Unable to apply moderation action'});}
});

router.get('/admin/settings',jwtChecker,adminChecker,async(req,res)=>{
  try {res.json({success:true,settings:await moderation.getSettings()});}
  catch(e){res.status(500).json({success:false,message:'Unable to load moderation settings'});}
});

router.put('/admin/settings',jwtChecker,adminChecker,async(req,res)=>{
  try {const settings=await moderation.updateSettings({adminId:req.user_id,highPriorityThreshold:req.body.high_priority_threshold,autoHideThreshold:req.body.auto_hide_threshold,criticalThreshold:req.body.critical_threshold});res.json({success:true,settings});}
  catch(e){res.status(e.status||500).json({success:false,message:e.status?e.message:'Unable to update moderation settings'});}
});

module.exports=router;

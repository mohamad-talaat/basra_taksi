const express = require('express');
const router = express.Router();
const { requireUser, requireSelfOrAdmin, bindBodyIdentity, blocked } = require('./middleware/auth_middleware');
const { limiters } = require('./middleware/http_hardening');
const { parseClientMessageId, saveOnce } = require('./lib/chat_dedup');

// محادثة الرحلة: يقرأها طرفاها فقط (إن كانت موجودة ويوجد participants)
const chatMemberGuard = (models) => async (req, res, next) => {
  try {
    if (req.admin || req.adminCompat || !req.user) return next();
    const chat = await models.Chat.findOne({ chatId: String(req.params.chatId) }).select('participants').lean();
    if (chat && Array.isArray(chat.participants) && chat.participants.length && !chat.participants.includes(req.user.uid)) {
      if (blocked(req, res, `chat ${req.params.chatId} not a participant`)) return;
    }
    return next();
  } catch (e) { return next(e); }
};

/**
 * Chat API - مسارات الشات
 * استبدال Firebase بـ VPS Database
 */

module.exports = (models, io) => {

    
    router.post('/send', limiters.collectionsWrite, requireUser, bindBodyIdentity('senderId'), async (req, res) => {
        try {
            const { chatId, senderId, receiverId, message, tripId } = req.body;

            if (!chatId || !senderId || !receiverId || !message || !tripId) {
                return res.status(400).json({ error: 'Missing required fields' });
            }
            if ([chatId, senderId, receiverId, message, tripId].some((v) => typeof v !== 'string') || message.length > 2000) {
                return res.status(400).json({ error: 'Invalid fields' });
            }

            
            const clientMessageId = parseClientMessageId(req.body.clientMessageId);
            const { message: newMessage, duplicate } = await saveOnce(models.Message, {
                chatId,
                senderId,
                receiverId,
                message: message.trim(),
                tripId,
                timestamp: new Date(),
                read: false,
                ...(clientMessageId ? { clientMessageId } : {})
            });
            // Retry of an already-saved message: answer with it, no second broadcast/push.
            if (duplicate) return res.json({ success: true, message: newMessage });

            
            await models.Chat.findOneAndUpdate(
                { chatId },
                {
                    chatId,
                    tripId,
                    participants: [senderId, receiverId],
                    lastMessage: message.trim(),
                    lastMessageTime: new Date(),
                    updatedAt: new Date()
                },
                { upsert: true, new: true }
            );

            
            
            const senderUser = await models.User.findOne({ uid: senderId }).select('name').lean();
            const senderName = senderUser?.name || 'مستخدم';

            if (global.io) {
                global.io.to(`user:${receiverId}`).emit('new_message', {
                    chatId,
                    message: newMessage.toObject(),
                    tripId,
                    senderName  
                });
            }

            
            setImmediate(async () => {
                try {
                    if (global.notificationService) {
                        const senderUser = await models.User.findOne({ uid: senderId }).select('name').lean();
                        const senderName = senderUser?.name || 'مستخدم';
                        await global.notificationService.sendToUser(
                            receiverId,
                            { title: `💬 رسالة من ${senderName}`, body: message.substring(0, 100) },
                            { chatId, tripId, action: 'open_chat', type: 'chat', senderName }
                        );
                    }
                } catch (e) { console.error('❌ Chat FCM error:', e.message); }
            });

            console.log(`✅ Message sent: ${chatId} | ${senderId} → ${receiverId}`);

            res.json({ success: true, message: newMessage });
        } catch (error) {
            console.error('❌ Send message error:', error);
            res.status(500).json({ error: error.message });
        }
    });

    
    router.get('/:chatId/messages', requireUser, chatMemberGuard(models), async (req, res) => {
        try {
            const { chatId } = req.params;
            const { limit = 50, before } = req.query;

            const query = { chatId };
            if (before) {
                query.timestamp = { $lt: new Date(before) };
            }

            const messages = await models.Message
                .find(query)
                .sort({ timestamp: -1 })
                .limit(parseInt(limit))
                .lean();

            
            messages.reverse();

            res.json({ success: true, messages });
        } catch (error) {
            console.error('❌ Get messages error:', error);
            res.status(500).json({ error: error.message });
        }
    });

    
    router.post('/:chatId/seen', requireUser, bindBodyIdentity('userId'), chatMemberGuard(models), async (req, res) => {
        try {
            const { chatId } = req.params;
            const { userId } = req.body;

            
            await models.Message.updateMany(
                {
                    chatId,
                    receiverId: userId,
                    read: false
                },
                {
                    read: true,
                    readAt: new Date()
                }
            );

            res.json({ success: true });
        } catch (error) {
            console.error('❌ Mark seen error:', error);
            res.status(500).json({ error: error.message });
        }
    });

    
    router.get('/:chatId/unread/:userId', requireSelfOrAdmin('userId'), async (req, res) => {
        try {
            const { chatId, userId } = req.params;

            const count = await models.Message.countDocuments({
                chatId,
                receiverId: userId,
                read: false
            });

            res.json({ success: true, count });
        } catch (error) {
            console.error('❌ Unread count error:', error);
            res.status(500).json({ error: error.message });
        }
    });

    return router;
};

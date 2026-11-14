const express = require('express');
const router = express.Router();

module.exports = (models) => {

    

    
    
    router.get('/trip-chats', async (req, res) => {
        try {
            const grouped = await models.Message.aggregate([
                { $sort: { timestamp: -1 } },
                { $group: {
                    _id: '$chatId',
                    chatId: { $first: '$chatId' },
                    tripId: { $first: '$tripId' },
                    lastMessage: { $first: '$message' },
                    lastMessageTime: { $first: '$timestamp' },
                    senderIds: { $addToSet: '$senderId' },
                    receiverIds: { $addToSet: '$receiverId' },
                }},
                { $sort: { lastMessageTime: -1 } },
                { $limit: 200 },
            ]);

            if (!grouped.length) return res.json({ chats: [] });

            const allUids = [...new Set(
                grouped.flatMap(c => [...(c.senderIds || []), ...(c.receiverIds || [])])
                    .filter(uid => uid && uid !== 'admin')
            )];

            const users = await models.User.find({ uid: { $in: allUids } })
                .select('uid name userType')
                .lean();

            const userMap = {};
            users.forEach(u => { userMap[u.uid] = u; });

            const enriched = grouped.map(chat => {
                const allParticipants = [...new Set([
                    ...(chat.senderIds || []),
                    ...(chat.receiverIds || [])
                ])].filter(uid => uid && uid !== 'admin');

                const participantDetails = {};
                allParticipants.forEach(uid => {
                    const u = userMap[uid];
                    participantDetails[uid] = {
                        name: u?.name || uid,
                        type: u?.userType === 'driver' ? 'driver' : 'rider',
                    };
                });

                return {
                    _id: chat.chatId,
                    chatId: chat.chatId,
                    tripId: chat.tripId,
                    lastMessage: chat.lastMessage,
                    lastMessageTime: chat.lastMessageTime,
                    participantDetails,
                };
            });

            res.json({ chats: enriched });
        } catch (e) {
            console.error('❌ admin trip-chats error:', e);
            res.status(500).json({ error: e.message });
        }
    });

    
    router.get('/trip-chats/:chatId/messages', async (req, res) => {
        try {
            const { chatId } = req.params;
            const messages = await models.Message.find({ chatId })
                .sort({ timestamp: 1 })
                .limit(200)
                .lean();

            const senderIds = [...new Set(messages.map(m => m.senderId).filter(Boolean))];
            const users = await models.User.find({ uid: { $in: senderIds } })
                .select('uid name userType')
                .lean();
            const userMap = {};
            users.forEach(u => { userMap[u.uid] = u; });

            const enriched = messages.map(m => ({
                ...m,
                senderType: m.senderId === 'admin' ? 'admin' : (userMap[m.senderId]?.userType || 'user'),
                senderName: m.senderId === 'admin' ? 'الإدارة' : (userMap[m.senderId]?.name || m.senderId),
            }));

            res.json({ messages: enriched });
        } catch (e) {
            console.error('❌ admin trip messages error:', e);
            res.status(500).json({ error: e.message });
        }
    });

    
    router.post('/trip-chats/:chatId/messages', async (req, res) => {
        try {
            const { chatId } = req.params;
            const { message, senderName = 'الإدارة' } = req.body;

            if (!message?.trim()) return res.status(400).json({ error: 'message required' });

            
            const lastMsg = await models.Message.findOne({ chatId }).lean();
            if (!lastMsg) return res.status(404).json({ error: 'Chat not found' });

            const receiverId = lastMsg.senderId; 

            const newMsg = new models.Message({
                chatId,
                senderId: 'admin',
                receiverId,
                message: message.trim(),
                tripId: lastMsg.tripId || '',
                senderType: 'admin',
                senderName,
                timestamp: new Date(),
                read: false,
            });
            await newMsg.save();

            if (global.io) {
                global.io.to(`user:${receiverId}`).emit('new_message', {
                    chatId, message: newMsg.toObject(), tripId: lastMsg.tripId,
                });
            }

            res.json({ success: true, message: newMsg });
        } catch (e) {
            console.error('❌ admin send trip message error:', e);
            res.status(500).json({ error: e.message });
        }
    });

    

    
    router.get('/support-chats', async (req, res) => {
        try {
            const chats = await models.SupportChat.find({})
                .sort({ updatedAt: -1 })
                .limit(200)
                .lean();
            res.json({ chats });
        } catch (e) {
            console.error('❌ admin support-chats error:', e);
            res.status(500).json({ error: e.message });
        }
    });

    
    router.get('/support-chats/:chatId/messages', async (req, res) => {
        try {
            const messages = await models.SupportChatMessage.find({ chatId: req.params.chatId })
                .sort({ timestamp: 1 })
                .limit(200)
                .lean();
            res.json({ messages });
        } catch (e) {
            console.error('❌ admin support messages error:', e);
            res.status(500).json({ error: e.message });
        }
    });

    
    router.post('/support-chats/:chatId/messages', async (req, res) => {
        try {
            const { chatId } = req.params;
            const { message, senderName = 'الإدارة' } = req.body;

            if (!message?.trim()) return res.status(400).json({ error: 'message required' });

            const newMsg = new models.SupportChatMessage({
                chatId,
                message: message.trim(),
                senderType: 'admin',
                senderName,
                timestamp: new Date(),
                read: false,
            });
            await newMsg.save();

            await models.SupportChat.findOneAndUpdate(
                { _id: chatId },
                { lastMessage: message.trim(), updatedAt: new Date() }
            );

            if (global.io) {
                global.io.to(`support:${chatId}`).emit('new_support_message', {
                    chatId, message: newMsg.toObject(),
                });
            }

            res.json({ success: true, message: newMsg });
        } catch (e) {
            console.error('❌ admin send support message error:', e);
            res.status(500).json({ error: e.message });
        }
    });

    
    router.patch('/support-chats/:chatId/status', async (req, res) => {
        try {
            const chat = await models.SupportChat.findByIdAndUpdate(
                req.params.chatId,
                { status: req.body.status, updatedAt: new Date() },
                { new: true }
            );
            if (!chat) return res.status(404).json({ error: 'Chat not found' });
            res.json({ success: true, chat });
        } catch (e) {
            console.error('❌ admin update support chat status error:', e);
            res.status(500).json({ error: e.message });
        }
    });

    return router;
};

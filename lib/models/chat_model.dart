class ChatMessage {
  final String? id;
  final String? tempId;
  final String chatId;
  final String senderId;
  final String receiverId;
  final String message;
  final String tripId;
  final DateTime timestamp;
  final bool read;
  final bool isSending;

  ChatMessage({
    this.id,
    this.tempId,
    required this.chatId,
    required this.senderId,
    required this.receiverId,
    required this.message,
    required this.tripId,
    required this.timestamp,
    this.read = false,
    this.isSending = false,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    // Try all possible timestamp key names from backend
    final rawTs = json['timestamp'] ?? json['createdAt'] ?? json['created_at'] ?? json['time'];
    DateTime parsedTime;
    if (rawTs is String && rawTs.isNotEmpty) {
      parsedTime = DateTime.tryParse(rawTs)?.toLocal() ?? DateTime.now();
    } else if (rawTs is int) {
      parsedTime = DateTime.fromMillisecondsSinceEpoch(rawTs).toLocal();
    } else {
      parsedTime = DateTime.now();
    }

    return ChatMessage(
      id: json['_id'] ?? json['id'],
      chatId: json['chatId'] ?? '',
      senderId: json['senderId'] ?? '',
      receiverId: json['receiverId'] ?? '',
      message: json['message'] ?? '',
      tripId: json['tripId'] ?? '',
      timestamp: parsedTime,
      read: json['read'] ?? false,
      isSending: false,
    );
  }

  Map<String, dynamic> toJson() => {
        'chatId': chatId,
        'senderId': senderId,
        'receiverId': receiverId,
        'message': message,
        'tripId': tripId,
      };
}

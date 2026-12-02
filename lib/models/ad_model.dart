import 'package:basra_taksi/config/backend_config.dart';

/// A popup ad served by `GET /api/ads/active`.
class AdModel {
  const AdModel({
    required this.id,
    required this.imageUrl,
    required this.expiresAt,
    required this.createdAt,
    this.linkUrl,
    this.targetAudience = 'both',
  });

  final String id;
  final String imageUrl;
  final String? linkUrl;
  final DateTime expiresAt;

  /// Canonical `both` | `rider` | `driver` (legacy spellings are normalised in [fromJson]).
  final String targetAudience;

  /// Publish time: ads are shown oldest-first.
  final DateTime createdAt;

  bool get hasLink => linkUrl != null;
  bool get isExpired => !expiresAt.isAfter(DateTime.now());

  /// Client-side guard behind the server filter: a role-specific ad never reaches the other role,
  /// and an unknown/missing [audience] only ever sees ads meant for everyone.
  bool isVisibleTo(String? audience) =>
      targetAudience == 'both' || targetAudience == audience;

  static String normalizeAudience(Object? raw) {
    switch (raw?.toString().trim().toLowerCase()) {
      case 'rider':
      case 'riders':
      case 'passenger':
      case 'passengers':
        return 'rider';
      case 'driver':
      case 'drivers':
      case 'captain':
      case 'captains':
        return 'driver';
      default:
        return 'both'; // both / all / everyone / missing
    }
  }

  /// [receivedAt] anchors `remaining_seconds` to the moment the response arrived,
  /// so a wrong device clock cannot keep an expired ad alive (or hide a valid one).
  factory AdModel.fromJson(Map<String, dynamic> json, {DateTime? receivedAt}) {
    final received = receivedAt ?? DateTime.now();
    final remaining = json['remaining_seconds'];
    final expiresAt = remaining is num
        ? received.add(Duration(seconds: remaining.toInt()))
        : DateTime.tryParse(json['expires_at']?.toString() ?? '')?.toLocal() ??
            received;

    return AdModel(
      id: json['id'].toString(),
      imageUrl: _resolveImageUrl(json['image_url'].toString()),
      linkUrl: _cleanLink(json['link_url']),
      targetAudience: normalizeAudience(json['target_audience']),
      expiresAt: expiresAt,
      createdAt:
          DateTime.tryParse(json['created_at']?.toString() ?? '')?.toLocal() ??
              expiresAt.subtract(const Duration(hours: 24)),
    );
  }

  /// Uploads may be stored with an internal host (http://ip:3000); always load them
  /// through the backend address this app is configured with.
  static String _resolveImageUrl(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.path.startsWith('/uploads/')) return raw;
    final base = BackendConfig.backendUrl.replaceFirst(RegExp(r'/+$'), '');
    return '$base${uri.path}';
  }

  /// Only absolute http(s) links are ever opened; anything else is treated as "no link".
  static String? _cleanLink(Object? raw) {
    final text = raw?.toString().trim() ?? '';
    if (text.isEmpty) return null;
    final uri = Uri.tryParse(text);
    final isWebUrl = uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
    return isWebUrl ? text : null;
  }
}

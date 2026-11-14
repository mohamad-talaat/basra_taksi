import 'package:flutter/material.dart';
import 'package:basra_taksi/models/trip_model.dart';

class RiderTypeConfig {
  final RiderType type;
  final String imageUrl;
  final List<Color> gradientColors;
  final bool isExternal;
  final String? externalUrl;

  const RiderTypeConfig({
    required this.type,
    required this.imageUrl,
    required this.gradientColors,
    this.isExternal = false,
    this.externalUrl,
  });

  Map<String, dynamic> toMap() => {
        'type': type.name,
        'imageUrl': imageUrl,
        'gradientColors': gradientColors.map((c) => c.value).toList(),
        'isExternal': isExternal,
        'externalUrl': externalUrl,
      };

  factory RiderTypeConfig.fromMap(Map<String, dynamic> map) {
    return RiderTypeConfig(
      type: RiderType.values.firstWhere(
        (e) => e.name == map['type'],
        orElse: () => RiderType.regularTaxi,
      ),
      imageUrl: map['imageUrl'] ?? '',
      gradientColors: (map['gradientColors'] as List<dynamic>?)
              ?.map((c) => Color(c as int))
              .toList() ??
          [Colors.orange.shade400, Colors.orange.shade600],
      isExternal: map['isExternal'] ?? false,
      externalUrl: map['externalUrl'],
    );
  }
}

const List<RiderTypeConfig> defaultRiderTypeConfigs = [
  RiderTypeConfig(
    type: RiderType.regularTaxi,
    imageUrl: 'assets/images/1.jpeg',
    gradientColors: [Color(0xFFFFA726), Color(0xFFFF6F00)],
  ),
  RiderTypeConfig(
    type: RiderType.delivery,
    imageUrl: 'assets/images/4.jpeg',
    gradientColors: [Color(0xFFAB47BC), Color(0xFF6A1B9A)],
  ),
  RiderTypeConfig(
    type: RiderType.lineService,
    imageUrl: 'assets/images/3.jpeg',
    gradientColors: [Color(0xFF66BB6A), Color(0xFF2E7D32)],
  ),
  RiderTypeConfig(
    type: RiderType.external,
    imageUrl: 'assets/images/2.jpeg',
    gradientColors: [Color(0xFF42A5F5), Color(0xFF1565C0)],
    isExternal: true,
    externalUrl: 'https://example.com/external-service',
  ),
];

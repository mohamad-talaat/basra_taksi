
class MapApiConfiguration {
  final List<String> apiKeys;
  final String mapTilerUrl;
  final String osmUrl;
  final int maxFailsBeforeSwitch;
  final bool autoSwitchEnabled;
  final int activeKeyIndex;

  MapApiConfiguration({
    required this.apiKeys,
    required this.mapTilerUrl,
    required this.osmUrl,
    required this.maxFailsBeforeSwitch,
    required this.autoSwitchEnabled,
    required this.activeKeyIndex,
  });

  factory MapApiConfiguration.fromJson(Map<String, dynamic>? json) {
    if (json == null) return MapApiConfiguration.defaultConfig();

    return MapApiConfiguration(
      apiKeys: (json['apiKeys'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList() ??
          ['93xnqwSvFL5bjYVx8oL2'], 
      
      mapTilerUrl: json['mapTilerUrl'] ?? 'https://api.maptiler.com/maps/streets-v2/{z}/{x}/{y}.png',
      osmUrl: json['osmUrl'] ?? 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      maxFailsBeforeSwitch: json['maxFailsBeforeSwitch'] ?? 3,
      autoSwitchEnabled: json['autoSwitchEnabled'] ?? true,
      activeKeyIndex: json['activeKeyIndex'] ?? 0,
    );
  }

  factory MapApiConfiguration.defaultConfig() {
    return MapApiConfiguration(
      apiKeys: ['93xnqwSvFL5bjYVx8oL2'],
      mapTilerUrl: 'https://api.maptiler.com/maps/streets-v2/{z}/{x}/{y}.png',
      osmUrl: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      maxFailsBeforeSwitch: 3,
      autoSwitchEnabled: true,
      activeKeyIndex: 0,
    );
  }
}
import 'package:latlong2/latlong.dart';

/// Hard geographic limit of the app: Basra governorate only. Every search
/// result (local data, MapTiler, Photon, cache) outside it is dropped.
class BasraBounds {
  static const double south = 29.95;
  static const double north = 31.15;
  static const double west = 46.95;
  static const double east = 48.65;

  /// lon,lat,lon,lat — the order geocoding APIs expect for `bbox`.
  static const String bboxLonLat = '46.95,29.95,48.65,31.15';

  static bool contains(double lat, double lng) =>
      lat >= south && lat <= north && lng >= west && lng <= east;

  static bool containsPoint(LatLng p) => contains(p.latitude, p.longitude);
}

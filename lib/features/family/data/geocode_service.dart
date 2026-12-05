import 'package:dio/dio.dart';

class GeocodeResult {
  const GeocodeResult({
    required this.lat,
    required this.lng,
    required this.label,
  });

  final double lat;
  final double lng;
  final String label;
}

/// Photon geocoder (web parity) with Nominatim fallback.
class GeocodeService {
  GeocodeService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 12),
                headers: const {
                  'User-Agent': 'FamilyTreeApp/1.0 (family-map)',
                  'Accept': 'application/json',
                },
              ),
            );

  final Dio _dio;
  final Map<String, GeocodeResult> _cache = {};

  Future<GeocodeResult?> geocodePlace(String query) async {
    final q = query.trim();
    if (q.isEmpty) return null;
    final key = q.toLowerCase();
    final cached = _cache[key];
    if (cached != null) return cached;

    final photon = await _geocodePhoton(q);
    if (photon != null) {
      _cache[key] = photon;
      return photon;
    }

    final nominatim = await _geocodeNominatim(q);
    if (nominatim != null) {
      _cache[key] = nominatim;
      return nominatim;
    }
    return null;
  }

  Future<GeocodeResult?> _geocodePhoton(String q) async {
    try {
      final res = await _dio.get(
        'https://photon.komoot.io/api/',
        queryParameters: {'q': q, 'limit': 1},
      );
      final data = res.data;
      final features = data is Map && data['features'] is List
          ? data['features'] as List
          : const [];
      if (features.isEmpty) return null;
      final feature = features.first;
      if (feature is! Map) return null;
      final geometry = feature['geometry'];
      final coords = geometry is Map ? geometry['coordinates'] : null;
      if (coords is! List || coords.length < 2) return null;
      final lng = (coords[0] as num).toDouble();
      final lat = (coords[1] as num).toDouble();
      final props = feature['properties'] is Map
          ? Map<String, dynamic>.from(feature['properties'] as Map)
          : <String, dynamic>{};
      final label = (props['name'] ??
              [
                props['city'],
                props['state'],
                props['country'],
              ]
                  .where((e) => e != null && e.toString().trim().isNotEmpty)
                  .join(', '))
          .toString();
      return GeocodeResult(
        lat: lat,
        lng: lng,
        label: label.isEmpty ? q : label,
      );
    } catch (_) {
      // Network/API errors are not cached so the next attempt can retry.
      return null;
    }
  }

  Future<GeocodeResult?> _geocodeNominatim(String q) async {
    try {
      final res = await _dio.get(
        'https://nominatim.openstreetmap.org/search',
        queryParameters: {
          'q': q,
          'format': 'json',
          'limit': 1,
        },
      );
      final data = res.data;
      if (data is! List || data.isEmpty) return null;
      final first = data.first;
      if (first is! Map) return null;
      final lat = double.tryParse(first['lat']?.toString() ?? '');
      final lng = double.tryParse(first['lon']?.toString() ?? '');
      if (lat == null || lng == null) return null;
      final label = (first['display_name'] ?? q).toString();
      return GeocodeResult(lat: lat, lng: lng, label: label);
    } catch (_) {
      return null;
    }
  }
}

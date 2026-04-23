import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

class LocationResult {
  final String? city;
  final String? error;

  const LocationResult._({this.city, this.error});
  bool get success => city != null;

  static const denied = LocationResult._(
    error: 'Permissão de localização negada.',
  );
  static const deniedForever = LocationResult._(
    error: 'Permissão bloqueada. Abra Configurações > App > Localização.',
  );
  static const disabled = LocationResult._(
    error: 'GPS desativado. Ative a localização nas configurações.',
  );
  static const timeout = LocationResult._(
    error: 'Não foi possível obter localização. Tente em local aberto.',
  );
  static const geocodingFailed = LocationResult._(
    error: 'Localização obtida, mas não foi possível identificar a cidade.',
  );
  static LocationResult withCity(String city) =>
      LocationResult._(city: city);
  static LocationResult unknown(Object e) =>
      LocationResult._(error: 'Erro: $e');
}

class LocationService {
  static Future<LocationResult> detectCity() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return LocationResult.disabled;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        return LocationResult.denied;
      }
      if (permission == LocationPermission.deniedForever) {
        return LocationResult.deniedForever;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
        ),
      ).timeout(
        const Duration(seconds: 15),
        onTimeout: () => throw TimeoutException(),
      );

      List<Placemark> placemarks;
      try {
        placemarks = await placemarkFromCoordinates(
          position.latitude,
          position.longitude,
        ).timeout(const Duration(seconds: 10));
      } catch (_) {
        return LocationResult.geocodingFailed;
      }

      if (placemarks.isEmpty) return LocationResult.geocodingFailed;

      final city = placemarks.first.locality;
      if (city == null || city.isEmpty) return LocationResult.geocodingFailed;

      return LocationResult.withCity(city);
    } on TimeoutException {
      return LocationResult.timeout;
    } catch (e) {
      return LocationResult.unknown(e);
    }
  }
}

class TimeoutException implements Exception {}

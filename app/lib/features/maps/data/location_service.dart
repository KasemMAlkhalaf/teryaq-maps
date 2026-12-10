import 'package:geolocator/geolocator.dart';

class LocationUnavailable implements Exception {
  const LocationUnavailable(this.message);

  final String message;

  @override
  String toString() => message;
}

class LocationService {
  const LocationService();

  /// Ensures location services and permission are available, throwing
  /// [LocationUnavailable] with a user-facing Arabic message otherwise.
  Future<void> ensureAccess() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationUnavailable('خدمة الموقع متوقفة على الجهاز.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw const LocationUnavailable('لم يتم السماح بالوصول إلى الموقع.');
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationUnavailable(
        'الوصول إلى الموقع مرفوض دائمًا. فعّله من إعدادات التطبيق.',
      );
    }
  }

  /// A single fresh fix, for when the caller can't wait on [positions].
  Future<Position> current() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
    } catch (_) {
      throw const LocationUnavailable('تعذّر تحديد موقعك الحالي.');
    }
  }

  Stream<Position> positions() => Geolocator.getPositionStream(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 5,
    ),
  );
}

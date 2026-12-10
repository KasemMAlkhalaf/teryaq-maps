import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'features/auth/data/auth_controller.dart';
import 'features/maps/data/location_service.dart';
import 'features/maps/data/place_details_service.dart';
import 'features/maps/data/places_repository.dart';
import 'features/maps/data/reviews_repository.dart';
import 'features/maps/data/routing_service.dart';
import 'features/maps/ui/map_screen.dart';
import 'features/taxi/data/ride_controller.dart';
import 'features/transit/data/transit_api.dart';

const _brandSeed = Color(0xFF0B7A6E);

class TeryaqApp extends StatelessWidget {
  const TeryaqApp({
    super.key,
    required this.placesRepository,
    required this.routingService,
    required this.detailsService,
    required this.reviewsRepository,
    required this.auth,
    required this.rides,
    required this.transitApi,
    this.transitRefresh = const Duration(seconds: 10),
    this.locationService = const LocationService(),
    this.showTiles = true,
  });

  final PlacesRepository placesRepository;
  final RoutingService routingService;
  final PlaceDetailsService detailsService;
  final ReviewsRepository reviewsRepository;
  final AuthController auth;
  final RideController rides;
  final TransitApi transitApi;
  final Duration? transitRefresh;
  final LocationService locationService;
  final bool showTiles;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ترياق',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: _brandSeed),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: _brandSeed,
          brightness: Brightness.dark,
        ),
      ),
      home: MapScreen(
        repository: placesRepository,
        routingService: routingService,
        detailsService: detailsService,
        reviewsRepository: reviewsRepository,
        auth: auth,
        rides: rides,
        transitApi: transitApi,
        transitRefresh: transitRefresh,
        locationService: locationService,
        showTiles: showTiles,
      ),
    );
  }
}

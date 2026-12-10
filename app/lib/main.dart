import 'package:flutter/material.dart';

import 'app.dart';
import 'features/auth/data/auth_api.dart';
import 'features/auth/data/auth_controller.dart';
import 'features/maps/data/nominatim_places_repository.dart';
import 'features/maps/data/place_details_service.dart';
import 'features/maps/data/places_repository.dart';
import 'features/maps/data/reviews_repository.dart';
import 'features/maps/data/routing_service.dart';
import 'features/taxi/data/ride_controller.dart';
import 'features/taxi/data/taxi_api.dart';
import 'features/transit/data/transit_api.dart';

void main() {
  final auth = AuthController(api: HttpAuthApi(), store: PrefsTokenStore())
    ..restore();
  final rides = RideController(
    api: HttpTaxiApi(token: () => auth.token),
    auth: auth,
  );
  runApp(
    TeryaqApp(
      placesRepository: CombinedPlacesRepository(
        local: InMemoryPlacesRepository(),
        remote: NominatimPlacesRepository(),
      ),
      routingService: OsrmRoutingService(),
      detailsService: OsmPlaceDetailsService(),
      reviewsRepository: LocalReviewsRepository(),
      auth: auth,
      rides: rides,
      transitApi: HttpTransitApi(),
    ),
  );
}

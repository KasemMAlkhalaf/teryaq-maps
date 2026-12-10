import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/place_extras.dart';

abstract class ReviewsRepository {
  /// Newest first.
  Future<List<Review>> reviewsFor(String placeId);
  Future<void> add(String placeId, Review review);
}

/// Stores reviews on this device only — a stand-in until the Teryaq backend
/// (accounts + shared reviews) exists. Swap for an API-backed implementation.
class LocalReviewsRepository implements ReviewsRepository {
  static const _prefix = 'reviews.';

  @override
  Future<List<Review>> reviewsFor(String placeId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_prefix$placeId');
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .cast<Map<String, dynamic>>()
          .map(Review.fromJson)
          .toList();
    } catch (_) {
      return []; // Corrupt or outdated data: start fresh rather than crash.
    }
  }

  @override
  Future<void> add(String placeId, Review review) async {
    final prefs = await SharedPreferences.getInstance();
    final reviews = [review, ...await reviewsFor(placeId)];
    await prefs.setString(
      '$_prefix$placeId',
      jsonEncode([for (final r in reviews) r.toJson()]),
    );
  }
}

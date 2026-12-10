import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/format.dart';
import '../../data/place_details_service.dart';
import '../../data/reviews_repository.dart';
import '../../models/place.dart';
import '../../models/place_extras.dart';
import 'add_review_dialog.dart';
import 'star_rating.dart';

/// Scrollable place details: photo, info, actions and reviews. Meant to sit
/// inside a [DraggableScrollableSheet], whose controller it receives.
class PlaceDetailsSheet extends StatefulWidget {
  const PlaceDetailsSheet({
    super.key,
    required this.place,
    required this.detailsService,
    required this.reviewsRepository,
    required this.onDirections,
    this.onTaxi,
    this.userLocation,
    this.scrollController,
  });

  final Place place;
  final PlaceDetailsService detailsService;
  final ReviewsRepository reviewsRepository;
  final VoidCallback onDirections;

  /// Order a Teryaq Taxi to this place; hidden when null.
  final VoidCallback? onTaxi;
  final LatLng? userLocation;
  final ScrollController? scrollController;

  @override
  State<PlaceDetailsSheet> createState() => _PlaceDetailsSheetState();
}

class _PlaceDetailsSheetState extends State<PlaceDetailsSheet> {
  PlaceExtras? _extras;
  List<Review>? _reviews;
  bool _copied = false;

  Place get _place => widget.place;

  @override
  void initState() {
    super.initState();
    widget.detailsService.details(_place).then((e) {
      if (mounted) setState(() => _extras = e);
    });
    _loadReviews();
  }

  Future<void> _loadReviews() async {
    final reviews = await widget.reviewsRepository.reviewsFor(_place.id);
    if (mounted) setState(() => _reviews = reviews);
  }

  Future<void> _addReview() async {
    final review = await showDialog<Review>(
      context: context,
      builder: (_) => AddReviewDialog(placeName: _place.name),
    );
    if (review == null) return;
    await widget.reviewsRepository.add(_place.id, review);
    await _loadReviews();
  }

  Future<void> _share() async {
    final p = _place.location;
    final lat = p.latitude.toStringAsFixed(5);
    final lon = p.longitude.toStringAsFixed(5);
    await Clipboard.setData(
      ClipboardData(
        text:
            '${_place.name}\nhttps://www.openstreetmap.org/?mlat=$lat&mlon=$lon#map=17/$lat/$lon',
      ),
    );
    if (!mounted) return;
    setState(() => _copied = true);
    Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  String? _distanceLabel() {
    final from = widget.userLocation;
    if (from == null) return null;
    return formatDistance(
      const Distance().as(LengthUnit.Meter, from, _place.location),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final extras = _extras;
    final reviews = _reviews;
    final average = reviews?.averageRating;
    final distance = _distanceLabel();
    final description = _place.description ?? extras?.description;

    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        if (extras == null)
          const _PhotoPlaceholder()
        else if (extras.photo case final photo?)
          _Photo(photo: photo),
        Row(
          children: [
            CircleAvatar(
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Icon(_place.category.icon),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_place.name, style: theme.textTheme.titleLarge),
                  Text(
                    [_place.category.label, ?distance].join(' · '),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (average != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                average.toStringAsFixed(1),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(width: 6),
              StarRating(rating: average),
              const SizedBox(width: 6),
              Text('(${reviews!.length})', style: theme.textTheme.bodySmall),
            ],
          ),
        ],
        if (description != null) ...[
          const SizedBox(height: 12),
          Text(description),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(Icons.directions),
                label: const Text('الاتجاهات'),
                onPressed: () {
                  Navigator.pop(context);
                  widget.onDirections();
                },
              ),
            ),
            if (widget.onTaxi case final onTaxi?) ...[
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  icon: const Icon(Icons.local_taxi),
                  label: const Text('تكسي'),
                  onPressed: () {
                    Navigator.pop(context);
                    onTaxi();
                  },
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            if (extras?.phone case final phone?) ...[
              IconButton.outlined(
                tooltip: 'اتصال',
                icon: const Icon(Icons.call),
                onPressed: () => launchUrl(Uri(scheme: 'tel', path: phone)),
              ),
              const SizedBox(width: 8),
            ],
            if (extras?.website case final website?) ...[
              IconButton.outlined(
                tooltip: 'الموقع الإلكتروني',
                icon: const Icon(Icons.language),
                onPressed: () => launchUrl(
                  Uri.parse(
                    website.startsWith('http') ? website : 'https://$website',
                  ),
                  mode: LaunchMode.externalApplication,
                ),
              ),
              const SizedBox(width: 8),
            ],
            IconButton.outlined(
              tooltip: _copied ? 'تم نسخ الرابط' : 'مشاركة',
              icon: Icon(_copied ? Icons.check : Icons.share),
              onPressed: _share,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_place.address case final address?)
          _InfoRow(icon: Icons.place_outlined, text: address),
        if (extras?.openingHours case final hours?)
          _InfoRow(icon: Icons.schedule, text: formatOpeningHours(hours)),
        if (extras?.phone case final phone?)
          _InfoRow(icon: Icons.call_outlined, text: phone, ltr: true),
        if (extras?.website case final website?)
          _InfoRow(icon: Icons.language, text: website, ltr: true),
        const Divider(height: 32),
        Row(
          children: [
            Expanded(
              child: Text('التقييمات', style: theme.textTheme.titleMedium),
            ),
            TextButton.icon(
              icon: const Icon(Icons.rate_review_outlined),
              label: const Text('أضف تقييمك'),
              onPressed: _addReview,
            ),
          ],
        ),
        if (reviews == null)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (reviews.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'لا توجد تقييمات بعد. كن أول من يقيّم هذا المكان!',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          )
        else
          for (final review in reviews) _ReviewTile(review: review),
        const SizedBox(height: 8),
        Text(
          'التقييمات محفوظة على جهازك حاليًا، وستصبح مشتركة بين المستخدمين قريبًا.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo({required this.photo});

  final PlacePhoto photo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.network(
              photo.url,
              height: 200,
              width: double.infinity,
              fit: BoxFit.cover,
              loadingBuilder: (context, child, progress) =>
                  progress == null ? child : const _PhotoPlaceholder(),
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
          if (photo.credit case final credit?)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                credit,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: TextDirection.ltr,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PhotoPlaceholder extends StatelessWidget {
  const _PhotoPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 200,
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text, this.ltr = false});

  final IconData icon;
  final String text;

  /// Phone numbers and URLs read left-to-right even in Arabic UI.
  final bool ltr;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              textDirection: ltr ? TextDirection.ltr : null,
              textAlign: TextAlign.start,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewTile extends StatelessWidget {
  const _ReviewTile({required this.review});

  final Review review;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = review.createdAt;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StarRating(rating: review.rating.toDouble(), size: 16),
              const SizedBox(width: 8),
              Text(
                '${d.day}/${d.month}/${d.year}',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          if (review.text.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(review.text),
          ],
        ],
      ),
    );
  }
}

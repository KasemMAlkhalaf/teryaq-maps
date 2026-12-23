import 'package:flutter/material.dart';

import '../../../core/api_client.dart';
import '../../../core/format.dart';
import '../data/ride_controller.dart';
import '../models/ride.dart';

/// Shows the expected fare and time, then orders the taxi.
/// Pops with true once the request is sent.
class TaxiRequestSheet extends StatefulWidget {
  const TaxiRequestSheet({
    super.key,
    required this.rides,
    required this.pickup,
    required this.dropoff,
  });

  final RideController rides;
  final RidePoint pickup;
  final RidePoint dropoff;

  @override
  State<TaxiRequestSheet> createState() => _TaxiRequestSheetState();
}

class _TaxiRequestSheetState extends State<TaxiRequestSheet> {
  TripQuote? _quote;
  String? _error;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _loadQuote();
  }

  Future<void> _loadQuote() async {
    setState(() => _error = null);
    try {
      final quote = await widget.rides.api.quote(
        widget.pickup.location,
        widget.dropoff.location,
      );
      if (mounted) setState(() => _quote = quote);
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    }
  }

  /// 'cash' or 'teryaq_pay' (offered when the server says Teryaq Bank is connected).
  String _payment = 'cash';

  Future<void> _order() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.rides.request(
        widget.pickup,
        widget.dropoff,
        paymentMethod: _payment,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = _message(e);
        });
      }
    }
  }

  static String _message(Object e) => e is ApiException
      ? e.message
      : e is Unauthenticated
      ? 'سجّل دخولك لتطلب تكسي.'
      : 'صار خطأ. حاول مرة تانية.';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quote = _quote;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.local_taxi, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text('ترياق تكسي', style: theme.textTheme.titleLarge),
              ],
            ),
            const SizedBox(height: 16),
            _Stop(icon: Icons.my_location, text: widget.pickup.label),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 11),
              child: SizedBox(
                height: 16,
                child: VerticalDivider(color: theme.colorScheme.outline),
              ),
            ),
            _Stop(icon: Icons.place, text: widget.dropoff.label),
            const SizedBox(height: 20),
            if (quote != null)
              Card.filled(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'السعر المتوقع',
                              style: theme.textTheme.labelMedium,
                            ),
                            Text(
                              formatFare(quote.fare, quote.currency),
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${formatDuration(quote.duration)}  ·  '
                        '${formatDistance(quote.distanceMeters)}',
                        style: theme.textTheme.titleSmall,
                      ),
                    ],
                  ),
                ),
              )
            else if (_error == null)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(),
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              if (quote == null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: _loadQuote,
                    child: const Text('إعادة المحاولة'),
                  ),
                ),
            ],
            if (quote != null &&
                quote.paymentMethods.contains('teryaq_pay')) ...[
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'cash',
                    label: Text('نقدًا'),
                    icon: Icon(Icons.payments_outlined),
                  ),
                  ButtonSegment(
                    value: 'teryaq_pay',
                    label: Text('ترياق بنك'),
                    icon: Icon(Icons.account_balance_wallet_outlined),
                  ),
                ],
                selected: {_payment},
                onSelectionChanged: (v) => setState(() => _payment = v.first),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              _payment == 'teryaq_pay'
                  ? 'السعر ثابت من هلأ، وبتدفع من محفظة ترياق بنك لما توصل.'
                  : 'السعر ثابت من هلأ، والدفع نقدًا للسائق.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: _sending
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.local_taxi),
              label: const Text('اطلب تكسي'),
              onPressed: quote == null || _sending ? null : _order,
            ),
          ],
        ),
      ),
    );
  }
}

class _Stop extends StatelessWidget {
  const _Stop({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}

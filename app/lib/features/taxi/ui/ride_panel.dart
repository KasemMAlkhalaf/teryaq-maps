import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/api_client.dart';
import '../../../core/format.dart';
import '../../maps/ui/widgets/star_rating.dart';
import '../data/ride_controller.dart';
import '../models/ride.dart';
import 'chat_screen.dart';

/// Bottom panel for the rider's taxi: searching, driver on the way, trip,
/// and the rating at the end.
class RidePanel extends StatefulWidget {
  const RidePanel({super.key, required this.rides, required this.ride});

  final RideController rides;
  final Ride ride;

  @override
  State<RidePanel> createState() => _RidePanelState();
}

class _RidePanelState extends State<RidePanel> {
  bool _busy = false;
  int _stars = 0;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is ApiException ? e.message : 'صار خطأ. حاول مرة تانية.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openChat(Ride ride, DriverInfo driver) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RideChatScreen(
          api: widget.rides.api,
          rideId: ride.id,
          peerName: driver.name,
          peerIsDriver: true,
          peerPhone: driver.phone,
          pollInterval: widget.rides.pollInterval == null
              ? null
              : const Duration(seconds: 3),
        ),
      ),
    );
    // Clears the unread badge right away instead of on the next poll.
    await widget.rides.refresh();
  }

  Future<void> _confirmCancel() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إلغاء الطلب؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('لا'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('إلغاء الطلب'),
          ),
        ],
      ),
    );
    if (yes == true) await _run(widget.rides.cancel);
  }

  @override
  Widget build(BuildContext context) {
    final ride = widget.ride;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: switch (ride.status) {
            RideStatus.requested => _searching(context, ride),
            RideStatus.completed => _rate(context, ride),
            _ => _withDriver(context, ride),
          },
        ),
      ),
    );
  }

  Widget _searching(BuildContext context, Ride ride) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                'عم ندوّر على سائق قريب…',
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'إلى ${ride.dropoff.label}  ·  ${formatFare(ride.fare, ride.currency)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _busy ? null : _confirmCancel,
          child: const Text('إلغاء الطلب'),
        ),
      ],
    );
  }

  Widget _withDriver(BuildContext context, Ride ride) {
    final theme = Theme.of(context);
    final driver = ride.driver;
    final headline = switch (ride.status) {
      RideStatus.accepted when ride.driverEta != null =>
        'السائق بيوصل خلال ${formatDuration(ride.driverEta!)}',
      RideStatus.arrived => 'السائق وصل لعندك',
      RideStatus.inProgress => 'بالطريق إلى ${ride.dropoff.label}',
      _ => ride.status.label,
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          headline,
          style: theme.textTheme.titleMedium?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.bold,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 12),
        if (driver != null)
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                child: Text(driver.name.characters.first),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            driver.name,
                            style: theme.textTheme.titleSmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (driver.rating.average case final avg?) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.star,
                            size: 16,
                            color: Colors.amber.shade700,
                          ),
                          Text(avg.toStringAsFixed(1)),
                        ],
                      ],
                    ),
                    Text(
                      driver.vehicle.description,
                      style: theme.textTheme.bodySmall,
                    ),
                    if (driver.company case final company?)
                      Text(company, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              // The plate is what riders look for on the street.
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: theme.colorScheme.outline),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    driver.vehicle.plate,
                    style: theme.textTheme.labelLarge,
                  ),
                ),
              ),
            ],
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            if (driver != null) ...[
              Expanded(
                child: FilledButton.tonalIcon(
                  icon: const Icon(Icons.call),
                  label: const Text('اتصل'),
                  onPressed: () =>
                      launchUrl(Uri(scheme: 'tel', path: driver.phone)),
                ),
              ),
              if (ride.chatOpen) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    icon: Badge(
                      isLabelVisible: ride.unreadMessages > 0,
                      label: Text('${ride.unreadMessages}'),
                      child: const Icon(Icons.chat_bubble_outline),
                    ),
                    label: const Text('راسل السائق'),
                    onPressed: () => _openChat(ride, driver),
                  ),
                ),
              ],
            ],
            if (ride.status != RideStatus.inProgress) ...[
              const SizedBox(width: 8),
              TextButton(
                onPressed: _busy ? null : _confirmCancel,
                child: const Text('إلغاء'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'الأجرة: ${formatFare(ride.fare, ride.currency)} · ${ride.payment.byWallet ? 'من محفظة ترياق بنك' : 'نقدًا'}',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _rate(BuildContext context, Ride ride) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('وصلت بالسلامة! 🎉', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'الأجرة ${formatFare(ride.fare, ride.currency)}'
          '${ride.driver == null ? '' : ' · كيف كان ${ride.driver!.name}؟'}',
        ),
        if (ride.payment.byWallet) ...[
          const SizedBox(height: 8),
          _WalletPayment(payment: ride.payment),
        ],
        const SizedBox(height: 8),
        StarPicker(value: _stars, onChanged: (v) => setState(() => _stars = v)),
        const SizedBox(height: 8),
        Row(
          children: [
            TextButton(
              onPressed: _busy ? null : widget.rides.dismiss,
              child: const Text('لاحقًا'),
            ),
            const Spacer(),
            FilledButton(
              onPressed: _stars == 0 || _busy
                  ? null
                  : () => _run(() => widget.rides.rate(_stars)),
              child: const Text('قيّم الرحلة'),
            ),
          ],
        ),
      ],
    );
  }
}

/// After a wallet-paid ride: open Teryaq Bank to pay, then the status
/// follows by itself (the ride is refreshed while it's on screen).
class _WalletPayment extends StatelessWidget {
  const _WalletPayment({required this.payment});

  final RidePayment payment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final link = payment.link;
    final paid = payment.status == 'paid';
    return Card.filled(
      key: const ValueKey('wallet-payment'),
      margin: EdgeInsets.zero,
      color: paid ? theme.colorScheme.primaryContainer : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  paid
                      ? Icons.check_circle
                      : Icons.account_balance_wallet_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(payment.label, style: theme.textTheme.titleSmall),
                ),
              ],
            ),
            if (link != null) ...[
              const SizedBox(height: 8),
              FilledButton.icon(
                icon: const Icon(Icons.open_in_new),
                label: const Text('ادفع بترياق بنك'),
                onPressed: () async {
                  final opened = await launchUrl(
                    Uri.parse(link),
                    mode: LaunchMode.externalApplication,
                  );
                  if (!opened && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'ثبّت تطبيق ترياق بنك لتدفع من محفظتك، أو ادفع للسائق نقدًا.',
                        ),
                      ),
                    );
                  }
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../core/syrian_phone.dart';
import '../data/auth_controller.dart';
import 'auth_screen.dart';

/// Avatar in the search bar: opens login when signed out, the account sheet
/// when signed in.
class AccountButton extends StatelessWidget {
  const AccountButton({
    super.key,
    required this.auth,
    this.onDriverMode,
    this.onVehicleTracker,
  });

  final AuthController auth;

  /// Opens the driver screen; the entry is hidden when null.
  final VoidCallback? onDriverMode;

  /// Opens the bus/microbus tracker; hidden when null.
  final VoidCallback? onVehicleTracker;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) {
        final user = auth.user;
        if (user == null) {
          return IconButton(
            tooltip: 'تسجيل الدخول',
            icon: const Icon(Icons.account_circle_outlined),
            onPressed: () => _openLogin(context),
          );
        }
        final scheme = Theme.of(context).colorScheme;
        return IconButton(
          tooltip: 'حسابي',
          onPressed: () => _openAccount(context),
          icon: CircleAvatar(
            radius: 15,
            backgroundColor: scheme.primary,
            foregroundColor: scheme.onPrimary,
            child: Text(
              user.name.characters.first.toUpperCase(),
              style: const TextStyle(fontSize: 14),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openLogin(BuildContext context) async {
    final signedIn = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => AuthScreen(auth: auth)),
    );
    if (signedIn == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('أهلاً ${auth.user?.name ?? ''}!')),
      );
    }
  }

  void _openAccount(BuildContext context) {
    final user = auth.user!;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        // Scrolls on short screens now that the sheet has several entries.
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 32,
                child: Text(
                  user.name.characters.first.toUpperCase(),
                  style: const TextStyle(fontSize: 28),
                ),
              ),
              const SizedBox(height: 12),
              Text(user.name, style: Theme.of(context).textTheme.titleLarge),
              Text(
                formatSyrianPhone(user.phone),
                textDirection: TextDirection.ltr,
              ),
              const SizedBox(height: 16),
              if (onDriverMode case final open?)
                ListTile(
                  leading: const Icon(Icons.local_taxi_outlined),
                  title: const Text('وضع السائق'),
                  subtitle: const Text('اشتغل سائق تكسي مع ترياق'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    open();
                  },
                ),
              if (onVehicleTracker case final open?)
                ListTile(
                  leading: const Icon(Icons.sensors),
                  title: const Text('تتبع مركبة'),
                  subtitle: const Text('لسائقي الباصات والسرافيس'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    open();
                  },
                ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.logout),
                  label: const Text('تسجيل الخروج'),
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    auth.logout();
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/api_client.dart';
import '../data/taxi_api.dart';
import '../models/ride.dart';

/// Chat between a ride's rider and its driver, kept fresh by polling.
///
/// Open from the moment a driver accepts until the trip ends; after that the
/// messages stay readable but the input is gone.
class RideChatScreen extends StatefulWidget {
  const RideChatScreen({
    super.key,
    required this.api,
    required this.rideId,
    required this.peerName,
    required this.peerIsDriver,
    this.peerPhone,
    this.pollInterval = const Duration(seconds: 3),
  });

  final TaxiApi api;
  final int rideId;

  /// The other side: shown in the title, with a call button for [peerPhone].
  final String peerName;
  final bool peerIsDriver;
  final String? peerPhone;

  /// Null turns polling off (tests).
  final Duration? pollInterval;

  @override
  State<RideChatScreen> createState() => _RideChatScreenState();
}

class _RideChatScreenState extends State<RideChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _messages = <RideMessage>[];
  List<String> _quickReplies = const [];
  bool _open = true;
  bool _loading = true;
  bool _sending = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.pollInterval case final every?) {
      _timer = Timer.periodic(every, (_) => _load(newOnly: true));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool newOnly = false}) async {
    try {
      final after = newOnly && _messages.isNotEmpty ? _messages.last.id : null;
      final thread = await widget.api.messages(widget.rideId, after: after);
      if (!mounted) return;
      setState(() {
        if (after == null) _messages.clear();
        final known = {for (final m in _messages) m.id};
        _messages.addAll(thread.messages.where((m) => !known.contains(m.id)));
        _open = thread.open;
        if (thread.quickReplies.isNotEmpty) _quickReplies = thread.quickReplies;
        _loading = false;
      });
      if (thread.messages.isNotEmpty) _scrollToEnd();
    } catch (_) {
      // A missed poll is retried by the next one; only the first load shows.
      if (mounted && _loading) setState(() => _loading = false);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send([String? text]) async {
    final body = (text ?? _input.text).trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final message = await widget.api.sendMessage(widget.rideId, body);
      if (!mounted) return;
      setState(() {
        if (!_messages.any((m) => m.id == message.id)) _messages.add(message);
        if (text == null) _input.clear();
      });
      _scrollToEnd();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is ApiException
                ? e.message
                : 'ما انبعتت الرسالة. جرّب مرة تانية.',
          ),
        ),
      );
      // The trip may have just ended: the next load says whether it's open.
      unawaited(_load(newOnly: true));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.peerName),
            Text(
              widget.peerIsDriver ? 'السائق' : 'الراكب',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          if (widget.peerPhone case final phone?)
            IconButton(
              tooltip: 'اتصال',
              icon: const Icon(Icons.call),
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: phone)),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _messages.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _open
                            ? 'ما في رسائل لسا. اكتب ${widget.peerIsDriver ? 'للسائق' : 'للراكب'} أو اختار رد جاهز.'
                            : 'ما في رسائل بهالرحلة.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    itemCount: _messages.length,
                    itemBuilder: (context, i) => _Bubble(message: _messages[i]),
                  ),
          ),
          if (_open) ...[
            if (_quickReplies.isNotEmpty)
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  children: [
                    for (final reply in _quickReplies)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ActionChip(
                          label: Text(reply),
                          onPressed: _sending ? null : () => _send(reply),
                        ),
                      ),
                  ],
                ),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        maxLength: 500,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: const InputDecoration(
                          hintText: 'اكتب رسالة…',
                          counterText: '',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      tooltip: 'إرسال',
                      icon: _sending
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.send),
                      onPressed: _sending ? null : () => _send(),
                    ),
                  ],
                ),
              ),
            ),
          ] else
            SafeArea(
              top: false,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                color: theme.colorScheme.surfaceContainerHighest,
                child: const Text(
                  'المحادثة مسكّرة: بتنفتح بس من وقت ما يقبل السائق لحد آخر الرحلة.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});

  final RideMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mine = message.mine;
    final time = TimeOfDay.fromDateTime(message.sentAt.toLocal());
    final hhmm =
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    return Align(
      // Mine on the far side, like most chat apps in Arabic.
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.75,
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: mine
                ? theme.colorScheme.primaryContainer
                : theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message.body, style: theme.textTheme.bodyLarge),
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(hhmm, style: theme.textTheme.labelSmall),
                  if (mine) ...[
                    const SizedBox(width: 4),
                    Icon(
                      message.read ? Icons.done_all : Icons.done,
                      size: 14,
                      color: message.read
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

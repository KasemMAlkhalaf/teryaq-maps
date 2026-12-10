import 'package:flutter/material.dart';

import '../../models/place_extras.dart';
import 'star_rating.dart';

/// Pops with the new [Review], or null if cancelled.
class AddReviewDialog extends StatefulWidget {
  const AddReviewDialog({super.key, required this.placeName});

  final String placeName;

  @override
  State<AddReviewDialog> createState() => _AddReviewDialogState();
}

class _AddReviewDialogState extends State<AddReviewDialog> {
  final _text = TextEditingController();
  int _rating = 0;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('قيّم ${widget.placeName}'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            StarPicker(
              value: _rating,
              onChanged: (v) => setState(() => _rating = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              maxLines: 3,
              maxLength: 500,
              decoration: const InputDecoration(
                hintText: 'شاركنا تجربتك (اختياري)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: _rating == 0
              ? null
              : () => Navigator.pop(
                  context,
                  Review(
                    rating: _rating,
                    text: _text.text.trim(),
                    createdAt: DateTime.now(),
                  ),
                ),
          child: const Text('نشر'),
        ),
      ],
    );
  }
}

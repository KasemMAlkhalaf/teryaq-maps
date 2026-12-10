import 'package:flutter/material.dart';

import '../../models/place.dart';

class CategoryChips extends StatelessWidget {
  const CategoryChips({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final PlaceCategory? selected;
  final ValueChanged<PlaceCategory?> onSelected;

  @override
  Widget build(BuildContext context) {
    final categories = PlaceCategory.filters;
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: categories.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final category = categories[i];
          final isSelected = category == selected;
          return FilterChip(
            avatar: Icon(category.icon, size: 18),
            label: Text(category.label),
            selected: isSelected,
            showCheckmark: false,
            onSelected: (_) => onSelected(isSelected ? null : category),
          );
        },
      ),
    );
  }
}

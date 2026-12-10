class PlacePhoto {
  const PlacePhoto({required this.url, this.credit});

  final String url;

  /// Author and/or license, shown under the photo as required by Commons.
  final String? credit;
}

/// Details fetched on demand when a place is opened.
class PlaceExtras {
  const PlaceExtras({
    this.phone,
    this.website,
    this.openingHours,
    this.description,
    this.photo,
  });

  static const empty = PlaceExtras();

  final String? phone;
  final String? website;

  /// Raw OSM `opening_hours` value; see [formatOpeningHours].
  final String? openingHours;
  final String? description;
  final PlacePhoto? photo;
}

class Review {
  const Review({required this.rating, required this.createdAt, this.text = ''});

  factory Review.fromJson(Map<String, dynamic> json) => Review(
    rating: json['rating'] as int,
    text: json['text'] as String? ?? '',
    createdAt: DateTime.parse(json['createdAt'] as String),
  );

  /// 1–5 stars.
  final int rating;
  final String text;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
    'rating': rating,
    'text': text,
    'createdAt': createdAt.toIso8601String(),
  };
}

extension ReviewStats on List<Review> {
  double? get averageRating =>
      isEmpty ? null : map((r) => r.rating).reduce((a, b) => a + b) / length;
}

const _days = {
  'Mo': 'الإثنين',
  'Tu': 'الثلاثاء',
  'We': 'الأربعاء',
  'Th': 'الخميس',
  'Fr': 'الجمعة',
  'Sa': 'السبت',
  'Su': 'الأحد',
  'PH': 'العطل الرسمية',
};

/// Makes the common subset of OSM `opening_hours` readable in Arabic:
/// one rule per line, Arabic day names. Unusual syntax passes through as is.
String formatOpeningHours(String raw) {
  if (raw.trim() == '24/7') return 'مفتوح على مدار الساعة';
  return raw
      .split(';')
      .map((rule) => rule.trim())
      .where((rule) => rule.isNotEmpty)
      .map(
        (rule) => rule
            .replaceAllMapped(
              RegExp(r'\b(Mo|Tu|We|Th|Fr|Sa|Su|PH)\b'),
              (m) => _days[m[1]]!,
            )
            .replaceAll(RegExp(r'\boff\b|\bclosed\b'), 'مغلق')
            .replaceAll('-', ' – ')
            .replaceAll(',', '، '),
      )
      .join('\n');
}

final _diacritics = RegExp('[ً-ْـ]');
final _alefVariants = RegExp('[أإآ]');

/// Normalizes Arabic text for search: strips diacritics and tatweel and
/// unifies letter variants users commonly type interchangeably.
String normalizeArabic(String input) => input
    .toLowerCase()
    .replaceAll(_diacritics, '')
    .replaceAll(_alefVariants, 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .trim();

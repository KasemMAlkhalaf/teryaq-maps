/// Mirrors `App\Support\SyrianPhone` on the server: accepts 0912345678,
/// 912345678, +963912345678, 00963…, spaces/dashes and Arabic-Indic digits;
/// returns E.164 (+963912345678) or null if it isn't a Syrian mobile number.
String? normalizeSyrianPhone(String input) {
  const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
  final buffer = StringBuffer();
  for (final ch in input.split('')) {
    final i = arabicDigits.indexOf(ch);
    buffer.write(i >= 0 ? '$i' : ch);
  }
  final digits = buffer.toString().replaceAll(RegExp(r'[\s\-().]'), '');

  final match =
      RegExp(r'^(?:\+|00)?963(9\d{8})$').firstMatch(digits) ??
      RegExp(r'^0?(9\d{8})$').firstMatch(digits);
  return match == null ? null : '+963${match[1]}';
}

/// +963912345678 → 0912 345 678, the way Syrians write their numbers.
String formatSyrianPhone(String e164) {
  if (!e164.startsWith('+963') || e164.length != 13) return e164;
  final local = '0${e164.substring(4)}';
  return '${local.substring(0, 4)} ${local.substring(4, 7)} ${local.substring(7)}';
}

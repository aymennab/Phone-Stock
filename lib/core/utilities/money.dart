import 'package:intl/intl.dart';

abstract final class Money {
  static final NumberFormat _centimesFormatter = NumberFormat.decimalPattern(
    'ar_DZ',
  );

  static int? centsFromText(String value) {
    final normalized = value.trim().replaceAll(RegExp(r'[^0-9]'), '');
    if (normalized.isEmpty) return null;
    return int.tryParse(normalized);
  }

  static String formatCentimes(int centimes) {
    return '${_centimesFormatter.format(centimes)} سنتيم';
  }
}

import 'package:intl/intl.dart';

class AppFormatters {
  AppFormatters._();

  static const Map<String, String> currencySymbols = {
    'INR': '₹',
    'NPR': 'रू',
    'USD': '\$',
    'EUR': '€',
    'GBP': '£',
    'AED': 'AED ',
    'SAR': 'SAR ',
    'PKR': 'Rs ',
    'BDT': '৳',
    'CAD': 'C\$',
    'AUD': 'A\$',
  };

  static String symbolFor(String currencyCode) =>
      currencySymbols[currencyCode.toUpperCase()] ?? '$currencyCode ';

  static String currency(double amount, {String currencyCode = 'INR'}) {
    final symbol = symbolFor(currencyCode);
    final fmt = NumberFormat.currency(
      symbol: symbol,
      decimalDigits: amount % 1 == 0 ? 0 : 2,
    );
    return fmt.format(amount);
  }

  static String compactCurrency(double amount, {String currencyCode = 'INR'}) {
    final symbol = symbolFor(currencyCode);
    final fmt = NumberFormat.compactCurrency(symbol: symbol, decimalDigits: 1);
    return fmt.format(amount);
  }

  static String number(double value) {
    if (value % 1 == 0) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(2);
  }

  static String date(DateTime dt, {String pattern = 'dd MMM yyyy'}) =>
      DateFormat(pattern).format(dt);

  static String dateTime(DateTime dt) =>
      DateFormat('dd MMM yyyy, hh:mm a').format(dt);

  static String shortDate(DateTime dt) => DateFormat('dd MMM').format(dt);

  static String isoDate(DateTime dt) => DateFormat('yyyy-MM-dd').format(dt);

  static DateTime startOfDay(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  static DateTime endOfDay(DateTime dt) =>
      DateTime(dt.year, dt.month, dt.day, 23, 59, 59, 999);
}

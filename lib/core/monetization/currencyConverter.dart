class CurrencyConverter {
  static const Map<String, double> _rates = {
    'USD': 0.000064,
    'EUR': 0.000059,
    'GBP': 0.000051,
    'JPY': 0.0097,
    'SGD': 0.000086,
    'MYR': 0.00028,
  };

  static const Map<String, String> _symbols = {
    'USD': '\$',
    'EUR': '€',
    'GBP': '£',
    'JPY': '¥',
    'SGD': 'S\$',
    'MYR': 'RM',
  };

  static const Map<String, int> _decimals = {
    'JPY': 0,
  };

  static String? localeCurrency(String locale) {
    final country = _countryFromLocale(locale).toUpperCase();
    if (country == 'ID') return null;
    final code = _countryToCurrency[country];
    return code ?? 'USD';
  }

  static String? convertIdr(int amount, String targetCurrency) {
    final rate = _rates[targetCurrency];
    if (rate == null) return null;
    final converted = amount * rate;
    final decimals = _decimals[targetCurrency] ?? 2;
    final formatted = converted < 1
        ? converted.toStringAsFixed(decimals)
        : converted.toStringAsFixed(decimals);
    final symbol = _symbols[targetCurrency] ?? targetCurrency;
    return '$symbol$formatted';
  }

  static String estimate(int amountIdr, String locale) {
    final currency = localeCurrency(locale);
    if (currency == null) return '';
    final converted = convertIdr(amountIdr, currency);
    if (converted == null) return '';
    return '$converted $currency';
  }

  static String _countryFromLocale(String locale) {
    if (locale.contains('_')) return locale.split('_').last;
    if (locale.contains('-')) {
      final parts = locale.split('-');
      if (parts.length >= 2 && parts[1].length == 2) return parts[1];
    }
    return locale.length >= 2 ? locale.substring(0, 2) : locale;
  }

  static const Map<String, String> _countryToCurrency = {
    'US': 'USD', 'TW': 'USD', 'PH': 'USD', 'VN': 'USD', 'TH': 'USD',
    'DE': 'EUR', 'FR': 'EUR', 'NL': 'EUR', 'IT': 'EUR', 'ES': 'EUR',
    'BE': 'EUR', 'AT': 'EUR', 'PT': 'EUR', 'FI': 'EUR', 'IE': 'EUR',
    'GB': 'GBP',
    'JP': 'JPY',
    'SG': 'SGD',
    'MY': 'MYR',
  };
}

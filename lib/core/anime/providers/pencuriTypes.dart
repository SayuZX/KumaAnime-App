enum PencuriErrorKind { network, timeout, http, blocked, notFound, invalidResponse }

class PencuriException implements Exception {
  final PencuriErrorKind kind;
  final int? statusCode;
  final String url;
  final String message;

  const PencuriException(this.kind, {this.statusCode, this.url = '', this.message = ''});

  bool get retryable =>
      kind == PencuriErrorKind.network ||
      kind == PencuriErrorKind.timeout ||
      (kind == PencuriErrorKind.http && (statusCode ?? 0) >= 500);

  @override
  String toString() => 'PencuriException(${kind.name}${statusCode != null ? ' $statusCode' : ''}) $url $message'.trim();
}

String pencuriString(dynamic value) {
  if (value == null) return '';
  return value.toString().trim();
}

String? pencuriOptString(dynamic value) {
  final s = pencuriString(value);
  return s.isEmpty ? null : s;
}

int? pencuriInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(pencuriString(value));
}

double? pencuriDouble(dynamic value) {
  if (value is num) return value.toDouble();
  final m = RegExp(r'\d+(?:[.,]\d+)?').firstMatch(pencuriString(value));
  if (m == null) return null;
  return double.tryParse(m.group(0)!.replaceAll(',', '.'));
}

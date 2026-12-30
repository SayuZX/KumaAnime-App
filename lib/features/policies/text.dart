import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

class PolicyText {
  const PolicyText(this.id);
  factory PolicyText.of(BuildContext context) =>
      PolicyText(Localizations.localeOf(context).languageCode == 'id');
  final bool id;
  String get appeals => id ? 'Ajukan banding' : 'How to appeal';
  String get language => id ? 'id' : 'en';
  String get center =>
      id ? 'Privasi, Keamanan & Kebijakan' : 'Privacy, Safety & Policies';
  String get contents => id ? 'Daftar isi' : 'Contents';
  String get history => id ? 'Riwayat perubahan' : 'Change history';
  String get review =>
      id ? 'Draf · Perlu tinjauan hukum' : 'Draft · Legal review required';
  String get pending => id ? 'Belum berlaku' : 'Not in effect';
  String updated(DateTime date) =>
      '${id ? 'Diperbarui' : 'Updated'} ${format(date)}';
  String effective(DateTime? date) =>
      '${id ? 'Mulai berlaku' : 'Effective'}: ${date == null ? pending : format(date)}';
  String format(DateTime date) => DateFormat.yMMMd(language).format(date);
  String get progress => id ? 'Progres membaca' : 'Reading progress';
  String get top => id ? 'Kembali ke atas' : 'Back to top';
  String get copy => id ? 'Salin tautan bagian' : 'Copy section link';
  String get copied => id ? 'Tautan disalin' : 'Link copied';
  String get copyFailed =>
      id ? 'Tautan tidak dapat disalin' : 'Could not copy link';
  String get search => id ? 'Cari di dokumen' : 'Find in document';
  String get searchTopics => id ? 'Cari topik' : 'Search topics';
  String get offline =>
      id ? 'Menampilkan salinan tersimpan' : 'Showing saved copy';
  String get refresh => id ? 'Periksa pembaruan' : 'Check for updates';
  String get current =>
      id ? 'Kebijakan sudah terbaru' : 'Policies are up to date';
  String get unavailable =>
      id ? 'Dokumen tidak tersedia' : 'Document unavailable';
  String get consent =>
      id ? 'Persetujuan NChat terakhir' : 'Last NChat agreement';
  String get missing =>
      id ? 'Tidak ada persetujuan tercatat' : 'No agreement on record';
  String get failed => id ? 'Catatan tidak tersedia' : 'Record unavailable';
  String get contact => id ? 'Hubungi dukungan' : 'Contact support';
}

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

class AnimeReportSheet extends StatefulWidget {
  final int animeId;
  final String title;

  const AnimeReportSheet({
    super.key,
    required this.animeId,
    required this.title,
  });

  static Future<void> show(BuildContext context, {required int animeId, required String title}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTokens.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => AnimeReportSheet(animeId: animeId, title: title),
    );
  }

  @override
  State<AnimeReportSheet> createState() => _AnimeReportSheetState();
}

class _AnimeReportSheetState extends State<AnimeReportSheet> {
  static const _categories = [
    'Musim Salah (Wrong Season)',
    'Episode Tidak Sesuai (Wrong Episodes)',
    'Judul / Info Salah (Incorrect Title/Info)',
    'Gambar / Sampul Salah (Wrong Artwork)',
    'Video / Stream Rusak (Broken Stream)',
    'Lainnya (Other)',
  ];

  String _selectedCategory = _categories.first;
  final _detailsCtrl = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _detailsCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null && FirebaseBootstrap.supportsMobile) {
      await FirebaseBootstrap.ensureSignedIn();
    }
    final uid = FirebaseAuth.instance.currentUser?.uid ?? 'anonymous';

    setState(() => _submitting = true);
    try {
      if (FirebaseBootstrap.supportsMobile && FirebaseBootstrap.initialized) {
        await NovaStore.instance.collection('reports').add({
          'type': 'anime_metadata_correction',
          'animeId': widget.animeId,
          'title': widget.title,
          'category': _selectedCategory,
          'details': _detailsCtrl.text.trim(),
          'reporterId': uid,
          'status': 'pending',
          'createdAt': NovaField.serverTimestamp(),
        });
      }
      if (mounted) {
        final message = AppLocalizations.of(context).msgReportSent;
        Navigator.pop(context);
        AppNotification.success(message);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _submitting = false);
        AppNotification.error('Gagal mengirim laporan: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Laporkan Info Anime',
                style: TextStyle(
                  color: palette.text,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              IconButton(
                icon: Icon(Icons.close_rounded, color: palette.textSub),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: palette.accent, fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          Text(
            'Kategori Masalah',
            style: TextStyle(color: palette.textSub, fontSize: 13),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _selectedCategory,
            dropdownColor: palette.background,
            style: TextStyle(color: palette.text, fontSize: 14),
            decoration: InputDecoration(
              filled: true,
              fillColor: palette.background,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
              ),
            ),
            items: _categories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
            onChanged: (v) {
              if (v != null) setState(() => _selectedCategory = v);
            },
          ),
          const SizedBox(height: 16),
          Text(
            'Detail Masalah (Opsional)',
            style: TextStyle(color: palette.textSub, fontSize: 13),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _detailsCtrl,
            maxLines: 3,
            style: TextStyle(color: palette.text, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Contoh: Episode tertukar dengan Season 1, atau judul salah...',
              hintStyle: TextStyle(color: palette.textSub.withValues(alpha: 0.6), fontSize: 13),
              filled: true,
              fillColor: palette.background,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
              ),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: palette.onAccent,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: AppLoading(color: Colors.white),
                    )
                  : const Text('Kirim Laporan', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }
}

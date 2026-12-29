import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';

class VerifiedStatus {
  final int cost;
  final int balance;
  final bool verified;
  final bool claimed;

  const VerifiedStatus({
    this.cost = VerifiedClaimService.orbsCost,
    this.balance = 0,
    this.verified = false,
    this.claimed = false,
  });

  bool get canClaim => !verified && balance >= cost;
  int get remaining => balance >= cost ? 0 : cost - balance;

  factory VerifiedStatus.fromMap(Map<String, dynamic> m) => VerifiedStatus(
        cost: (m['cost'] as num?)?.toInt() ?? VerifiedClaimService.orbsCost,
        balance: (m['balance'] as num?)?.toInt() ?? 0,
        verified: m['verified'] == true,
        claimed: m['claimed'] == true,
      );
}

class VerifiedClaimService {
  VerifiedClaimService._();

  static final VerifiedClaimService instance = VerifiedClaimService._();

  static const int orbsCost = 6500;
  static const String botUid = 'orbs-verified-bot';
  static const String botName = 'Orbs Verified';

  final MonetizationBackend _backend = MonetizationBackend.instance;

  Future<VerifiedStatus> status() async {
    final data = await _backend.call('verified.status', const {});
    return VerifiedStatus.fromMap(data);
  }

  Future<String?> claim() async {
    try {
      await _backend.call('verified.claim', const {});
      return null;
    } on MonetizationException catch (err) {
      Logs.app.log('[VERIFY] claim rejected: ${err.reason}');
      return err.reason;
    } catch (err) {
      Logs.app.log('[VERIFY] claim failed: $err');
      return 'unknown';
    }
  }

  Future<String?> openBotChat() async {
    final chat = ChatService.instance;
    if (!chat.available || chat.uid == null) return null;
    try {
      final conv = await chat.openConversationWith(botUid);
      await _seedIntro(conv.id);
      return conv.id;
    } catch (err) {
      Logs.app.log('[VERIFY] open bot chat failed: $err');
      return null;
    }
  }

  Future<void> _seedIntro(String convId) async {
    try {
      await _backend.call('verified.botSeed', {'conversationId': convId});
    } catch (err) {
      Logs.app.log('[VERIFY] seed intro failed: $err');
    }
  }

  Future<void> botCommand(String convId, String sourceMessageId) async {
    await _backend.call('verified.botCommand', {
      'conversationId': convId,
      'sourceMessageId': sourceMessageId,
    });
  }

  static const String introPreview =
      'Selamat datang di layanan verifikasi Nova.';

  static const String introMessage = '''**Verifikasi Akun Nova**

Selamat datang di layanan resmi verifikasi akun. Lencana terverifikasi menandakan bahwa akun Anda telah dikonfirmasi oleh tim Nova.

**Syarat pengajuan**
Kumpulkan **6.500 Orbs** melalui Event Orbs. Orbs dapat diperoleh dari program referral, aktivitas menonton, dan misi harian.

**Cara mengajukan**
Setelah saldo Orbs Anda mencukupi, kirim pesan dengan format berikut:

`KLAIM VERIFIED`

Sistem akan memverifikasi saldo Anda secara otomatis. Bila memenuhi syarat, 6.500 Orbs akan dipotong dan lencana terverifikasi langsung aktif pada profil Anda.

**Ketentuan**
• Lencana bersifat permanen dan tidak dapat dipindahtangankan.
• Orbs yang telah dipotong tidak dapat dikembalikan.
• Pengajuan hanya dapat dilakukan satu kali per akun.
• Penyalahgunaan dapat berakibat pencabutan lencana.

Ketik `SALDO` untuk memeriksa jumlah Orbs Anda saat ini.''';

  bool isClaimCommand(String text) {
    final t = text.trim().toUpperCase();
    return t == 'KLAIM VERIFIED' || t == 'CLAIM VERIFIED';
  }

  bool isBalanceCommand(String text) {
    final t = text.trim().toUpperCase();
    return t == 'SALDO' || t == 'BALANCE';
  }

  String balanceReply(VerifiedStatus s) {
    if (s.verified) {
      return '''**Status Akun: Terverifikasi**

Akun Anda sudah memiliki lencana terverifikasi. Tidak ada tindakan lebih lanjut yang diperlukan.

Saldo Orbs Anda saat ini: **${_fmt(s.balance)} Orbs**.''';
    }
    if (s.canClaim) {
      return '''**Saldo Mencukupi**

Saldo Orbs Anda: **${_fmt(s.balance)} Orbs**
Biaya verifikasi: **${_fmt(s.cost)} Orbs**

Anda sudah memenuhi syarat. Kirim `KLAIM VERIFIED` untuk melanjutkan proses verifikasi.''';
    }
    return '''**Saldo Belum Mencukupi**

Saldo Orbs Anda: **${_fmt(s.balance)} Orbs**
Biaya verifikasi: **${_fmt(s.cost)} Orbs**
Kekurangan: **${_fmt(s.remaining)} Orbs**

Kumpulkan sisa Orbs melalui Event Orbs, lalu kirim `KLAIM VERIFIED` kembali.''';
  }

  String claimSuccessReply(int balanceAfter) {
    return '''**Verifikasi Berhasil**

Selamat, akun Anda kini terverifikasi. Lencana centang biru telah aktif dan akan tampil di profil serta seluruh percakapan Anda.

Rincian transaksi:
• Biaya verifikasi: **${_fmt(orbsCost)} Orbs**
• Sisa saldo: **${_fmt(balanceAfter)} Orbs**

Terima kasih telah menjadi bagian dari komunitas Nova.''';
  }

  String claimFailureReply(String reason, VerifiedStatus s) {
    switch (reason) {
      case 'already_verified':
        return '''**Pengajuan Tidak Diproses**

Akun Anda sudah terverifikasi sebelumnya. Lencana hanya dapat diklaim satu kali.''';
      case 'insufficient_orbs':
        return '''**Saldo Tidak Mencukupi**

Saldo Orbs Anda: **${_fmt(s.balance)} Orbs**
Biaya verifikasi: **${_fmt(s.cost)} Orbs**
Kekurangan: **${_fmt(s.remaining)} Orbs**

Silakan kumpulkan sisa Orbs terlebih dahulu melalui Event Orbs.''';
      case 'sign_in_required':
        return '''**Sesi Berakhir**

Sesi Anda telah berakhir. Silakan masuk kembali, lalu ulangi pengajuan.''';
      default:
        return '''**Pengajuan Gagal Diproses**

Terjadi kendala teknis saat memproses pengajuan Anda. Saldo Orbs Anda tidak berkurang.

Silakan coba beberapa saat lagi. Bila kendala berlanjut, hubungi tim dukungan.''';
    }
  }

  String unknownCommandReply() {
    return '''**Perintah Tidak Dikenali**

Gunakan salah satu perintah berikut:

• `KLAIM VERIFIED` — mengajukan lencana terverifikasi
• `SALDO` — memeriksa jumlah Orbs Anda''';
  }

  static String _fmt(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i += 1) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    return buf.toString();
  }
}

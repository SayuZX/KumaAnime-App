import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/features/nchat/standing/standing_copy.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

const _adminRoles = {'admin', 'administrator', 'developer', 'owner', 'founder'};

bool isNovaAdmin(UserProfile profile) =>
    !profile.anonymous &&
    (_adminRoles.contains(profile.role.trim().toLowerCase()) ||
        profile.permissions.any(
          (p) => _adminRoles.contains(p.trim().toLowerCase()),
        ));

bool canModerateNova(UserProfile profile) =>
    !profile.anonymous &&
    profile.role.trim().toLowerCase() != 'guest' &&
    (profile.role.trim().toLowerCase() == 'moderator' ||
        profile.permissions.any((p) => p.trim().toLowerCase() == 'moderator') ||
        isNovaAdmin(profile));

const moderationFeatures = [
  'messages',
  'images',
  'stickers',
  'voice',
  'calls',
  'friends',
  'createSpaces',
  'profile',
  'board',
  'community',
  'rooms',
  'together',
];
const moderationCategories = [
  'spam',
  'harassment',
  'hate',
  'unsafe',
  'impersonation',
  'other',
];
const moderationSeverities = ['low', 'medium', 'high'];
const moderationDurations = [5, 60, 360, 1440, 4320, 10080];

extension ModerationCopy on AppLocalizations {
  String modLabel(String key) {
    final id = localeName == 'id';
    return switch (key) {
      'center' => id ? 'Pusat Moderator' : 'Moderator Center',
      'tools' => id ? 'Alat Moderasi' : 'Moderation Tools',
      'dashboard' => id ? 'Dasbor moderasi' : 'Moderation Dashboard',
      'users' => id ? 'Kelola pengguna' : 'User Management',
      'standing' => ncStanding,
      'reports' => id ? 'Pusat laporan' : 'Report Center',
      'history' => id ? 'Riwayat moderasi' : 'Moderation History',
      'notes' => id ? 'Catatan internal moderator' : 'Internal Moderator Notes',
      'statistics' => id ? 'Statistik moderasi' : 'Moderation Statistics',
      'appeals' => id ? 'Banding tertunda' : 'Pending Appeals',
      'violations' => id ? 'Pelanggaran aktif' : 'Active Violations',
      'restrictions' => id ? 'Pembatasan aktif' : 'Active Restrictions',
      'suspensions' => id ? 'Permohonan penangguhan' : 'Suspension Requests',
      'viewStanding' => id ? 'Lihat status akun' : 'View Account Standing',
      'viewUserStanding' => id ? 'Lihat status pengguna' : 'View User Standing',
      'viewReports' => id ? 'Lihat laporan' : 'View Reports',
      'violationHistory' => id ? 'Riwayat pelanggaran' : 'Violation History',
      'warning' => id ? 'Beri peringatan' : 'Issue Warning',
      'warnUser' => id ? 'Peringatkan pengguna' : 'Warn User',
      'issue' || 'violation' => id ? 'Tambah pelanggaran' : 'Add Violation',
      'timeout' => id ? 'Terapkan timeout' : 'Apply Timeout',
      'timeoutUser' => id ? 'Beri timeout pengguna' : 'Timeout User',
      'restriction' => id ? 'Batasi akun' : 'Restrict Account',
      'resetAvatar' => id ? 'Atur ulang avatar' : 'Reset Avatar',
      'resetBanner' => id ? 'Atur ulang banner' : 'Reset Banner',
      'resetName' => id ? 'Atur ulang nama tampilan' : 'Reset Display Name',
      'removeBio' => id ? 'Hapus bio' : 'Remove Bio',
      'removePost' => id ? 'Hapus postingan Board' : 'Remove Board Post',
      'note' => id ? 'Tambah catatan moderator' : 'Add Moderator Note',
      'requestSuspension' => id ? 'Ajukan penangguhan' : 'Request Suspension',
      'deleteMessage' => ncDeleteMessage,
      'deleteEveryone' => ncDeleteForEveryone,
      'sendStanding' =>
        id ? 'Kirim ke Status Akun' : 'Send to Account Standing',
      'createCase' => id ? 'Buat kasus moderasi' : 'Create Moderation Case',
      'removeMember' => id ? 'Keluarkan dari grup' : 'Remove from Group',
      'room.kick' ||
      'room.ban' ||
      'room.unban' ||
      'room.mute' ||
      'room.unmute' ||
      'removeComment' ||
      'clan.disband' ||
      'clan.kick' => standingAction(key),
      'restrictMedia' => id ? 'Batasi berbagi media' : 'Restrict Media Sharing',
      'escalateReport' => id ? 'Teruskan laporan' : 'Escalate Report',
      'pending' => id ? 'Tertunda' : 'Pending',
      'under_review' => id ? 'Dalam peninjauan' : 'Under Review',
      'mine' => id ? 'Ditugaskan kepada saya' : 'Assigned to Me',
      'resolved' => id ? 'Selesai' : 'Resolved',
      'dismissed' => id ? 'Ditolak' : 'Dismissed',
      'escalated' => id ? 'Diteruskan' : 'Escalated',
      'claim' => id ? 'Ambil kasus' : 'Claim case',
      'resolve' => id ? 'Selesaikan' : 'Resolve',
      'dismiss' => id ? 'Tolak laporan' : 'Dismiss',
      'escalate' => id ? 'Teruskan ke admin' : 'Escalate to admin',
      'approve' => id ? 'Setujui' : 'Approve',
      'reject' => id ? 'Tolak' : 'Reject',
      'approved' => id ? 'Disetujui' : 'Approved',
      'rejected' => id ? 'Ditolak' : 'Rejected',
      'review' => id ? 'Tinjau banding' : 'Review appeal',
      'appeal' => ncStandingAppeal,
      'revoke' => id ? 'Cabut tindakan' : 'Revoke action',
      'revoked' => ncStandingRevoked,
      'expire' || 'expired' => ncStandingExpired,
      'previous' => id ? 'Pelanggaran sebelumnya' : 'Previous violations',
      'active' => ncStandingActive,
      'legacy' => id ? 'Catatan lama' : 'Imported record',
      'update' => id ? 'Pembaruan akun' : 'Account update',
      'suspend' => id ? 'Tangguhkan 7 hari' : 'Suspend for 7 days',
      'ban' => id ? 'Blokir permanen' : 'Permanent ban',
      'caseId' => id ? 'ID kasus' : 'Case ID',
      'evidence' => id ? 'Bukti' : 'Evidence',
      'moderator' => 'Moderator',
      'search' =>
        id
            ? 'UID, nama pengguna, atau nama tampilan'
            : 'UID, username or display name',
      'assigned' => id ? 'Penanggung jawab' : 'Assigned to',
      'decision' => ncStandingDecision,
      'reason' => ncStandingReason,
      'confirm' => id ? 'Konfirmasi' : 'Confirm',
      'cancel' => ncCancel,
      'details' => id ? 'Detail kasus' : 'Case details',
      'duration' => ncStandingDuration,
      'category' => id ? 'Kategori' : 'Category',
      'severity' => id ? 'Tingkat keparahan' : 'Severity',
      'features' => id ? 'Fitur yang dibatasi' : 'Restricted features',
      'noResults' => id ? 'Tidak ada hasil.' : 'No results.',
      'saved' => caSaved,
      'low' => id ? 'Ringan' : 'Low',
      'medium' => id ? 'Sedang' : 'Medium',
      'high' => id ? 'Berat' : 'High',
      'spam' => id ? 'Spam dan gangguan' : 'Spam and disruption',
      'harassment' => id ? 'Pelecehan' : 'Harassment',
      'hate' => id ? 'Ujaran kebencian' : 'Hate speech',
      'unsafe' => id ? 'Konten berbahaya' : 'Unsafe content',
      'impersonation' => id ? 'Penyamaran identitas' : 'Impersonation',
      'other' => id ? 'Lainnya' : 'Other',
      'messages' => id ? 'Mengirim pesan' : 'Sending messages',
      'images' => id ? 'Gambar dan video' : 'Images and videos',
      'stickers' => id ? 'Stiker dan GIF' : 'Stickers and GIFs',
      'voice' => id ? 'Pesan suara' : 'Voice notes',
      'calls' => id ? 'Panggilan' : 'Calls',
      'friends' => id ? 'Permintaan pertemanan' : 'Friend requests',
      'createSpaces' =>
        id ? 'Membuat grup dan klan' : 'Creating groups and clans',
      'profile' => id ? 'Mengubah profil' : 'Editing the profile',
      'board' => id ? 'Postingan Board' : 'Board posts',
      'community' => id ? 'Fitur komunitas' : 'Community features',
      'rooms' => id ? 'Ruang suara' : 'Voice Rooms',
      'together' => id ? 'Nonton bersama' : 'Watch Together',
      'watch' => ncStandingWatch,
      'media' => ncStandingMedia,
      'spaces' => ncStandingSpaces,
      'nchat' => ncStandingNChat,
      'message' => id ? 'Pesan' : 'Message',
      'member' => id ? 'Anggota' : 'Member',
      'room' => id ? 'Ruang obrolan' : 'Chat room',
      'clan' => id ? 'Klan' : 'Clan',
      'profile_post' => id ? 'Postingan profil' : 'Profile post',
      'profile_comment' => id ? 'Komentar profil' : 'Profile comment',
      'board_post' => id ? 'Postingan komunitas' : 'Community post',
      'board_comment' => id ? 'Komentar komunitas' : 'Community comment',
      _ => key,
    };
  }
}

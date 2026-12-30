import 'package:kumaanime/core/audio/spatial/spatial_audio.dart';
import 'package:material_ui/material_ui.dart';

class AudioText {
  const AudioText(this.id);

  factory AudioText.of(BuildContext context) =>
      AudioText(Localizations.localeOf(context).languageCode == 'id');

  final bool id;

  String get title => id ? 'Audio & Pemutaran' : 'Audio & Playback';
  String get summary => id
      ? 'Audio spasial, output, equalizer, dan efek audio'
      : 'Spatial audio, output, equalizer and audio effects';
  String get spatial => id ? 'Audio Spasial' : 'Spatial Audio';
  String get spatialDetail => id
      ? 'Posisi suara, preset, dan demo dengan headphone'
      : 'Speaker placement, presets and a headphone demo';
  String get output => id ? 'Output Audio' : 'Audio Output';
  String get effects => id ? 'Efek Audio' : 'Audio Effects';
  String get playback => id ? 'Preferensi Pemutaran' : 'Playback Preferences';
  String get advanced =>
      id ? 'Pengaturan Audio Lanjutan' : 'Advanced Audio Settings';
  String get presets => id ? 'Preset suara' : 'Sound presets';
  String get tuning => id ? 'Sesuaikan suara' : 'Fine-tune sound';
  String get reset => id ? 'Atur ulang audio spasial' : 'Reset spatial audio';
  String get demo => id ? 'Putar demo' : 'Play demo';
  String get stop => id ? 'Hentikan' : 'Stop preview';
  String get pick => id ? 'Pilih berkas' : 'Choose file';
  String get original => id ? 'Audio Asli' : 'Original Audio';
  String get drag =>
      id ? 'Geser untuk mengatur sudut' : 'Drag to adjust the angle';
  String get headphones => id
      ? 'Gunakan headphone untuk mendengar arah suara dengan jelas.'
      : 'Use headphones to hear where each sound comes from.';
  String get youtube => id
      ? 'YouTube tetap memakai pemutar resmi. Hanya fitur audio spasial bawaan sistem yang dapat digunakan jika tersedia dan diizinkan.'
      : 'YouTube uses its official player. Only your system’s spatial audio can apply, when available and permitted.';
  String get systemSpatial => id
      ? 'Sistem melaporkan dukungan audio spasial. Ini tidak berarti efek sedang aktif.'
      : 'Your system reports spatial audio support. This does not mean it’s active.';
  String get managed => id
      ? 'Ganti perangkat melalui kontrol output media di sistem. Nova mengikuti output yang dipilih sistem.'
      : 'Switch devices in your system’s media controls. Nova follows the system output.';
  String get currentOutput => id ? 'Output saat ini' : 'Current output';
  String get sourceLabel => id ? 'Sumber audio' : 'Audio source';
  String get compatibility => id
      ? 'Coba demo atau berkas stereo lokal tanpa DRM (32–96 kHz). Format lain diputar tanpa efek spasial Nova.'
      : 'Try the demo or a DRM-free local stereo file (32–96 kHz). Other formats bypass Nova’s spatial effects.';
  String get unsupported => id
      ? 'Nova tidak dapat memproses audio di perangkat ini. Pemutaran biasa tetap tersedia.'
      : 'Nova can’t process audio on this device. Regular playback is still available.';
  String get unavailable => id
      ? 'Audio diputar tanpa efek spasial Nova. Coba lagi atau ganti output.'
      : 'Nova’s spatial effects are bypassed. Try again or switch outputs.';
  String get startNatural => id
      ? 'Demo dan pratinjau berkas akan mengaktifkan preset Alami. Gunakan headphone untuk hasil terbaik.'
      : 'The demo and file preview turn on the Natural preset. Headphones work best.';

  String device(SpatialAudioCapabilities caps) {
    if (caps.device.trim().isNotEmpty) return caps.device;
    return switch (caps.route) {
      'speaker' => id ? 'Speaker bawaan' : 'Built-in speaker',
      'wired' => id ? 'Output kabel' : 'Wired output',
      'bluetooth' => 'Bluetooth',
      'usb' => 'USB',
      'hdmi' => 'HDMI',
      _ => id ? 'Output belum diketahui' : 'Output not reported',
    };
  }

  String source(SpatialSource source) => switch (source) {
    SpatialSource.none => id ? 'Tidak ada pemutaran' : 'Nothing playing',
    SpatialSource.demo => id ? 'Demo audio' : 'Audio demo',
    SpatialSource.localAudio => id ? 'Audio lokal' : 'Local audio',
    SpatialSource.localVideo => id ? 'Video lokal' : 'Local video',
    SpatialSource.youtube => 'YouTube',
    SpatialSource.world => 'Nova World',
    SpatialSource.unsupported => id ? 'Sumber lain' : 'Other source',
  };

  String status(SpatialAudioStatus status) => switch (status) {
    SpatialAudioStatus.active => id ? 'Aktif' : 'Active',
    SpatialAudioStatus.inactive => id ? 'Tidak aktif' : 'Inactive',
    SpatialAudioStatus.initializing => id ? 'Menyiapkan audio' : 'Initializing',
    SpatialAudioStatus.unsupportedDevice =>
      id ? 'Perangkat tidak didukung' : 'Unsupported Device',
    SpatialAudioStatus.unsupportedSource =>
      id ? 'Sumber audio tidak didukung' : 'Unsupported Audio Source',
    SpatialAudioStatus.unavailable =>
      id ? 'Pemrosesan tidak tersedia' : 'Processing Unavailable',
  };

  String error(String code) => switch (code) {
    'focus' =>
      id
          ? 'Audio sedang digunakan. Coba lagi setelah pemutaran atau panggilan selesai.'
          : 'Audio is in use. Try again after playback or your call ends.',
    'save' =>
      id
          ? 'Perubahan belum tersimpan. Coba lagi.'
          : 'Changes weren’t saved. Please try again.',
    'unavailable' =>
      id
          ? 'Pemrosesan terhenti. Coba lagi atau gunakan output lain.'
          : 'Processing stopped. Try again or switch outputs.',
    'pick' =>
      id
          ? 'Berkas tidak dapat dibuka. Pilih berkas audio lokal lain.'
          : 'Couldn’t open this file. Choose another local audio file.',
    _ =>
      id
          ? 'Pratinjau tidak dapat diputar. Coba demo atau pilih berkas lain.'
          : 'Couldn’t play the preview. Try the demo or choose another file.',
  };

  String preset(SpatialAudioPreset preset) => switch (preset) {
    SpatialAudioPreset.off => id ? 'Mati' : 'Off',
    SpatialAudioPreset.natural => id ? 'Alami' : 'Natural',
    SpatialAudioPreset.studio => 'Studio',
    SpatialAudioPreset.music => id ? 'Musik' : 'Music',
    SpatialAudioPreset.cinema => id ? 'Sinema' : 'Cinema',
    SpatialAudioPreset.concert => id ? 'Konser' : 'Concert',
    SpatialAudioPreset.gaming => id ? 'Gim' : 'Gaming',
    SpatialAudioPreset.custom => id ? 'Kustom' : 'Custom',
  };

  String parameter(SpatialParameter parameter) => switch (parameter) {
    SpatialParameter.intensity =>
      id ? 'Intensitas spasial' : 'Spatial intensity',
    SpatialParameter.width => id ? 'Lebar stereo' : 'Stereo width',
    SpatialParameter.room => id ? 'Ukuran ruang' : 'Room size',
    SpatialParameter.reverb => id ? 'Gema' : 'Reverb',
    SpatialParameter.angle => id ? 'Sudut speaker' : 'Speaker angle',
    SpatialParameter.distance => id ? 'Jarak' : 'Distance',
    SpatialParameter.gain => id ? 'Penguatan output' : 'Output gain',
    SpatialParameter.profile => id ? 'Profil headphone' : 'Headphone profile',
  };

  List<String> get profiles => id
      ? const ['Seimbang', 'Hangat', 'Cerah']
      : const ['Balanced', 'Warm', 'Bright'];

  String value(SpatialParameter p, double v) {
    String decimal(int places) {
      final text = v.toStringAsFixed(places);
      return id ? text.replaceFirst('.', ',') : text;
    }

    return switch (p) {
      SpatialParameter.angle => '${v.round()}°',
      SpatialParameter.distance => '${decimal(2)} m',
      SpatialParameter.gain => '${v > 0 ? '+' : ''}${decimal(1)} dB',
      SpatialParameter.profile => profiles[v.round()],
      _ => '${(v * 100).round()}%',
    };
  }
}

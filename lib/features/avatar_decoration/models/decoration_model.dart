import 'package:flutter/foundation.dart';

enum DecorationSlot { avatar, effect, nameplate }

// Old snapshots and pre-upgrade favorites can outlive a catalog release.
const _retiredDecorations = {
  'nova_fern',
  'nova_lagoon',
  'nova_fireflies',
  'nova_frost',
  'nova_maple',
  'nova_bloom',
  'effect_kyoto',
  'effect_sakura',
  'effect_stardust',
  'effect_tide',
  'effect_neon',
};

String activeDecorationId(String id) =>
    _retiredDecorations.contains(id) ? 'none' : id;

@immutable
class DecorationModel {
  const DecorationModel._({
    required this.id,
    required this.title,
    required this.description,
    required this.descriptionEn,
    required this.collection,
    required this.frames,
    required this.durationMs,
    required this.ticksPerSecond,
    required this._ends,
  });

  final String id, title, description, descriptionEn, collection;
  final int frames, durationMs, ticksPerSecond;
  final List<int> _ends;

  String get staticAsset => 'assets/decorations/static/$id.webp';
  String get thumbnailAsset => 'assets/decorations/thumbnails/$id.webp';

  // WebP holds milliseconds, but APNG frame delays are rational numbers.
  // Round absolute deadlines only, never each frame or even each loop.
  int endMicros(int index) =>
      (((index ~/ frames) * _ends.last + _ends[index % frames]) * 1000000 +
          ticksPerSecond ~/ 2) ~/
      ticksPerSecond;

  factory DecorationModel.fromJson(Map<String, dynamic> row) {
    final frames = row['frames'] as int;
    final ticks = row['ticksPerSecond'] as int;
    final delays = (row['delayTicks'] as List).cast<int>();
    final id = row['id'] as String;
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$').hasMatch(id) ||
        frames < 1 ||
        ticks <= 0 ||
        row['loop'] != 0 ||
        (delays.length != 1 && delays.length != frames) ||
        delays.any((d) => d <= 0)) {
      throw FormatException('Invalid decoration: $id');
    }
    var total = 0;
    return DecorationModel._(
      id: id,
      title: row['title'] as String,
      description: row['description'] as String,
      descriptionEn: (row['descriptionEn'] ?? row['description']) as String,
      collection: row['collection'] as String,
      frames: frames,
      durationMs: row['durationMs'] as int,
      ticksPerSecond: ticks,
      ends: List.generate(
        frames,
        (i) => total += delays[i % delays.length],
        growable: false,
      ),
    );
  }

  static const wraith = DecorationModel._(
    id: 'wraith',
    title: 'Nova Wraith',
    collection: 'Nova',
    description: 'Tengkorak melayang di dalam kabut ungu.',
    descriptionEn: 'Floating skulls drift through a violet mist.',
    frames: 1,
    durationMs: 3000,
    ticksPerSecond: 1,
    ends: [3],
  );
}

enum DecorationMotion { always, interaction, profileOnly }

enum AnimationQuality { automatic, balanced, high }

@immutable
class DecorationPreferences {
  const DecorationPreferences({
    this.enabled = true,
    this.showInChat = true,
    this.reduceMotion = false,
    this.batterySaver = false,
    this.dataSaver = false,
    this.quality = AnimationQuality.automatic,
    this.motion = DecorationMotion.always,
  });

  final bool enabled, showInChat, reduceMotion, batterySaver, dataSaver;
  final AnimationQuality quality;
  final DecorationMotion motion;

  DecorationPreferences copyWith({
    bool? enabled,
    bool? showInChat,
    bool? reduceMotion,
    bool? batterySaver,
    bool? dataSaver,
    AnimationQuality? quality,
    DecorationMotion? motion,
  }) => DecorationPreferences(
    enabled: enabled ?? this.enabled,
    showInChat: showInChat ?? this.showInChat,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    batterySaver: batterySaver ?? this.batterySaver,
    dataSaver: dataSaver ?? this.dataSaver,
    quality: quality ?? this.quality,
    motion: motion ?? this.motion,
  );

  factory DecorationPreferences.fromMap(Map values) => DecorationPreferences(
    enabled: values['enabled'] != false,
    showInChat: values['showInChat'] != false,
    reduceMotion: values['reduceMotion'] == true,
    batterySaver: values['batterySaver'] == true,
    dataSaver: values['dataSaver'] == true,
    quality: AnimationQuality.values.where((q) => q.name == values['quality']).firstOrNull ?? AnimationQuality.automatic,
    motion:
        DecorationMotion.values
            .where((mode) => mode.name == values['motion'])
            .firstOrNull ??
        DecorationMotion.always,
  );

  Map<String, Object> toMap() => {
    'version': 2,
    'enabled': enabled,
    'showInChat': showInChat,
    'reduceMotion': reduceMotion,
    'batterySaver': batterySaver,
    'dataSaver': dataSaver,
    'quality': quality.name,
    'motion': motion.name,
  };
}

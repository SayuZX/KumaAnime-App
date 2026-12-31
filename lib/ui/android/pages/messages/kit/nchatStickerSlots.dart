import 'dart:async';

import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:kumaanime/features/nchat/performance/performance.dart';

/// One handle per sticker state, including local Bunny artwork. Request from
/// build (also when ineligible), and release on disposal. Callbacks run after
/// the current frame's synchronous build and never resurrect removed rows.
final class NChatStickerSlots {
  NChatStickerSlots(this._onAvailable);

  final VoidCallback _onAvailable;
  static final _playing = <NChatStickerSlots>{};
  static final _waiting = <NChatStickerSlots>{};
  static bool _scheduled = false;
  static int _videos = 0;
  bool _video = false;

  bool request(bool eligible, NChatTier tier, {bool video = false}) {
    if (!eligible) {
      release();
      return false;
    }
    final limit = switch (tier) {
      NChatTier.lite => 1,
      NChatTier.balanced => 3,
      NChatTier.high => 6,
    };
    final decoders = tier == NChatTier.high ? 2 : 1;
    if (_playing.contains(this)) {
      if (_video == video && _playing.length <= limit && (!video || _videos <= decoders)) {
        return true;
      }
      release();
    }
    if (_playing.length >= limit || video && _videos >= decoders) {
      _waiting.add(this);
      return false;
    }
    _waiting.remove(this);
    _playing.add(this);
    _video = video;
    if (video) _videos++;
    return true;
  }

  void release() {
    _waiting.remove(this);
    if (!_playing.remove(this)) return;
    if (_video) _videos--;
    if (_scheduled || _waiting.isEmpty) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      for (final next in _waiting.toList(growable: false)) {
        if (_waiting.contains(next)) next._onAvailable();
      }
    });
  }
}

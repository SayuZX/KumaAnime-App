import 'dart:math';

import '../models/sticker_model.dart';
import '../services/sticker_registry.dart';

/// Owned by a room route. Non-empty rooms never draw a sticker; reconnects,
/// overlays and rebuilds of the empty widget retain the route's first draw.
final class GreetingStickerController {
  static final _random = Random();
  static int? _last;

  late final StickerModel sticker = _choose();

  static StickerModel _choose() {
    final options = StickerRegistry.greetings;
    final skip = options.length > 1 ? _last : null;
    var next = _random.nextInt(options.length - (skip == null ? 0 : 1));
    if (skip != null && next >= skip) next++;
    _last = next;
    return options[next];
  }
}

import 'dart:async';

import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatStickerSlots.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_room/animations/message_animation.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../models/sticker_model.dart';
import '../services/sticker_cache_service.dart';

class AnimatedSticker extends StatefulWidget {
  const AnimatedSticker({
    super.key,
    required this.sticker,
    required this.size,
    this.room,
    this.visible = true,
  });

  final StickerModel sticker;
  final double size;
  final String? room;
  final bool visible;

  @override
  State<AnimatedSticker> createState() => _AnimatedStickerState();
}

class _AnimatedStickerState extends State<AnimatedSticker>
    with WidgetsBindingObserver {
  final _settings = NChatSettings.instance;
  late final _motion = Listenable.merge([
    for (final key in ['animateStickers', 'disableAnimations', 'motionPercent'])
      _settings.changes(key),
  ]);
  late bool _foreground;
  late final _slots = NChatStickerSlots(() {
    if (mounted) setState(() {});
  });
  Timer? _interaction;

  void _preview() {
    _interaction?.cancel();
    _interaction = Timer(const Duration(milliseconds: 2880), () {
      if (mounted) setState(() => _interaction = null);
    });
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance..addObserver(this);
    _foreground =
        binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_foreground != active) setState(() => _foreground = active);
  }

  @override
  void dispose() {
    _interaction?.cancel();
    _slots.release();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Widget _still() => Image.asset(
    widget.sticker.still,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
    errorBuilder: (context, _, _) => Center(
      child: AppIcon(
        AppIcons.stickyNote01,
        color: context.appColors.textSub,
        size: widget.size * .4,
      ),
    ),
  );

  Widget _animated(BuildContext context) {
    final sticker = widget.sticker;
    final compact = Image.asset(
      sticker.animation,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => _still(),
    );
    if (NChatPerformance.watch(context) == NChatTier.lite) return compact;
    final original = StickerCacheService.original(
      sticker,
      widget.size * MediaQuery.devicePixelRatioOf(context),
      widget.room,
    );
    if (original == null) return compact;
    return Image(
      image: original,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
      frameBuilder: (_, frame, index, _) => index == null ? compact : frame,
      errorBuilder: (_, _, _) => compact,
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.sticker.label(AppLocalizations.of(context)),
    image: true,
    child: RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: ListenableBuilder(
          listenable: _motion,
          builder: (context, _) {
            final tier = NChatPerformance.watch(context);
            final eligible =
                widget.visible &&
                _foreground &&
                TickerMode.valuesOf(context).enabled &&
                ModalRoute.isCurrentOf(context) != false &&
                roomMotion(context) != Duration.zero &&
                NovaMotion.intensity > 0 &&
                _settings.flag('animateStickers', room: widget.room);
            final lite = tier == NChatTier.lite;
            final play = _slots.request(eligible && (!lite || _interaction != null), tier);
            final art = play ? _animated(context) : _still();
            if (!eligible || !lite) return art;
            // Pointer feedback must not compete with tap-to-send or long-press actions.
            return Listener(onPointerDown: (_) => _preview(), child: art);
          },
        ),
      ),
    ),
  );
}

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/profile/decoration_flags.dart';
import 'package:kumaanime/core/ui/animations/app_animations.dart';

import '../../avatar_decoration/models/decoration_model.dart';
import '../animation/cosmetic_art.dart';
import '../controllers/decoration_controller.dart';
import '../providers/cosmetic_provider.dart';

class NovaNameplate extends StatefulWidget {
  const NovaNameplate({
    super.key,
    required this.uid,
    required this.child,
    this.inChat = true,
    this.animate = false,
  }) : previewId = null,
       playId = null;

  const NovaNameplate.preview({
    super.key,
    required this.previewId,
    required this.child,
    this.animate = true,
    this.playId,
  }) : uid = null,
       inChat = false;

  final String? uid, previewId;
  final Object? playId;
  final Widget child;
  final bool inChat, animate;

  @override
  State<NovaNameplate> createState() => _NovaNameplateState();
}

class _NovaNameplateState extends State<NovaNameplate> {
  final _controller = DecorationController.instance;
  ValueListenable<String?>? _selection;
  String? _openingPlate;
  bool _suppressed = false;

  void _bind() {
    final uid = widget.uid;
    if (uid != null && SocialService.validProfileUid(uid)) {
      _selection = _controller.selections.retain(
        uid,
        slot: DecorationSlot.nameplate,
      )..addListener(_changed);
    }
  }

  void _unbind(String? uid) {
    if (_selection == null) return;
    _selection!.removeListener(_changed);
    _controller.selections.release(uid!);
    _selection = null;
  }

  void _changed() => setState(() {});

  @override
  void initState() {
    super.initState();
    _bind();
    _controller.settings.addListener(_changed);
    ProfileDecorationFlags.effects.addListener(_changed);
  }

  @override
  void didUpdateWidget(NovaNameplate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid) {
      _unbind(oldWidget.uid);
      _openingPlate = null;
      _suppressed = false;
      _bind();
    }
  }

  @override
  void dispose() {
    _unbind(widget.uid);
    _controller.settings.removeListener(_changed);
    ProfileDecorationFlags.effects.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prefs = _controller.preferences;
    final id = widget.previewId ?? _selection?.value;
    final flags = NChatSettings.instance;
    final visible =
        !flags.flag('disableDecorations') &&
        (widget.previewId != null ||
            (prefs.enabled && (!widget.inChat || prefs.showInChat)));
    final profile = !widget.inChat && widget.uid != null;
    if (profile && id != null && id.startsWith('nameplate_')) {
      _openingPlate ??= id;
    }
    final motion =
        widget.animate &&
        !flags.flag('dataSaver') &&
        !flags.flag('disableProfileEffects') &&
        !widget.inChat &&
        TickerMode.valuesOf(context).enabled &&
        !prefs.batterySaver &&
        !prefs.reduceMotion &&
        !AppAnimations.disabled(context);
    if (profile &&
        _openingPlate != null &&
        (!visible || !motion || id != _openingPlate)) {
      _suppressed = true;
    }
    final play = motion && !_suppressed;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        if (visible && id != null && id.startsWith('nameplate_'))
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CosmeticProvider(
                  id: id,
                  builder: (context, item) {
                    if (item == null || item.slot != DecorationSlot.nameplate)
                      return const SizedBox.shrink();
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: ShaderMask(
                        blendMode: BlendMode.dstIn,
                        shaderCallback: (rect) => const LinearGradient(
                          colors: [
                            Color(0x08ffffff),
                            Color(0x19ffffff),
                            Color(0x52ffffff),
                            Color(0x20ffffff),
                          ],
                          stops: [0, .52, .84, 1],
                        ).createShader(rect),
                        child: CosmeticArt(
                          item: item,
                          animate: play,
                          thumbnail: !play,
                          playId: widget.playId ?? widget.uid,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        KeyedSubtree(key: const ValueKey('identity'), child: widget.child),
      ],
    );
  }
}

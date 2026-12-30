import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/profile/decoration_flags.dart';
import 'package:kumaanime/core/ui/animations/app_animations.dart';

import '../../avatar_decoration/models/decoration_model.dart';
import '../../profile_customization/renderers/nameplate_renderer.dart';
import '../../profile_customization/widgets/nameplate_container.dart';
import '../controllers/decoration_controller.dart';
import '../providers/cosmetic_provider.dart';

class NovaNameplate extends StatefulWidget {
  const NovaNameplate({
    super.key,
    required this.uid,
    required this.child,
    this.inChat = false,
    this.animate = false,
    this.chatEntryId,
  }) : previewId = null,
       loadingIndicator = null,
       playId = null;

  const NovaNameplate.preview({
    super.key,
    required this.previewId,
    required this.child,
    this.animate = true,
    this.playId,
    this.loadingIndicator,
  }) : uid = null,
       chatEntryId = null,
       inChat = false;

  final String? uid, previewId, chatEntryId;
  final Widget? loadingIndicator;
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
  int _replay = 0;

  bool _claimEntrance() {
    final id = widget.chatEntryId;
    if (id == null || _replay != 0) return true;
    final bucket = PageStorage.maybeOf(context);
    if (bucket == null) return true;
    const key = ValueKey('nova.chat.nameplate.entrances');
    var seen =
        bucket.readState(context, identifier: key) as Set<(String?, String)>?;
    if (seen == null) {
      seen = <(String?, String)>{};
      bucket.writeState(context, seen, identifier: key);
    }
    if (!seen.add((widget.uid, id))) return false;
    if (seen.length > 1024) seen.remove(seen.first);
    return true;
  }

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
    if (oldWidget.uid != widget.uid ||
        oldWidget.chatEntryId != widget.chatEntryId) {
      _replay = 0;
    }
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
            (prefs.enabled &&
                (!widget.inChat || flags.flag('showNameplatesInChat'))));
    final profile = !widget.inChat && widget.uid != null;
    if (profile && id != null && id.startsWith('nameplate_')) {
      _openingPlate ??= id;
    }
    final motion =
        widget.animate &&
        !flags.flag('dataSaver') &&
        !flags.flag('simplifiedChat') &&
        !flags.flag('disableAnimations') &&
        flags.number('motionPercent') > 0 &&
        !flags.flag('disableProfileEffects') &&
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
    final decorated = visible && id != null && id.startsWith('nameplate_');
    return NameplateContainer(
      onReplay: decorated && play && widget.inChat
          ? () => setState(() => _replay++)
          : null,
      art: !decorated
          ? null
          : CosmeticProvider(
              id: id,
              builder: (context, item) {
                if (item == null || item.slot != DecorationSlot.nameplate) {
                  return const SizedBox.shrink();
                }
                return NameplateRenderer(
                  item: item,
                  animate: play,
                  playId: widget.inChat
                      ? (widget.uid, widget.chatEntryId, _replay)
                      : widget.playId ?? widget.uid,
                  claimEntrance: widget.inChat ? _claimEntrance : null,
                  loadingIndicator: widget.loadingIndicator,
                );
              },
            ),
      child: widget.child,
    );
  }
}

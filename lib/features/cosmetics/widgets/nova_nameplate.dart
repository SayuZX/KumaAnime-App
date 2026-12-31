import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/profile/decoration_flags.dart';
import 'package:kumaanime/core/ui/animations/app_animations.dart';

import '../../avatar_decoration/models/decoration_model.dart';
import '../../profile_customization/renderers/nameplate_renderer.dart';
import '../../profile_customization/widgets/nameplate_container.dart';
import '../animation/cosmetic_art.dart';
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
    this.stripHeight = 0,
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
    this.stripHeight = 0,
  }) : uid = null,
       chatEntryId = null,
       inChat = false;

  final String? uid, previewId, chatEntryId;
  final Widget? loadingIndicator;
  final Object? playId;
  final Widget child;
  final bool inChat, animate;
  final double stripHeight;

  @override
  State<NovaNameplate> createState() => _NovaNameplateState();
}

class _NovaNameplateState extends State<NovaNameplate> {
  final _controller = DecorationController.instance;
  ValueListenable<String?>? _selection;
  int _replay = 0;

  bool _claimEntrance() {
    final entry = widget.chatEntryId;
    if (entry == null || _replay != 0) return true;
    // Balanced plays the first visible group per sender, not every message.
    final id = NChatPerformance.effectsTier(context) == NChatTier.balanced
        ? ''
        : entry;
    final bucket = PageStorage.maybeOf(context);
    if (bucket == null) return true;
    const key = ValueKey('nova.chat.nameplate.entrances');
    var seen = bucket.readState(context, identifier: key)
        as Set<(String?, String?, String)>?;
    if (seen == null) {
      seen = <(String?, String?, String)>{};
      bucket.writeState(context, seen, identifier: key);
    }
    if (!seen.add((widget.uid, _selection?.value, id))) return false;
    if (seen.length > 1024) seen.remove(seen.first);
    return true;
  }

  bool get _visible {
    final flags = NChatSettings.instance;
    return !flags.flag('disableDecorations') &&
        (widget.previewId != null ||
            (_controller.preferences.enabled &&
                (!widget.inChat || flags.flag('showNameplatesInChat'))));
  }

  void _bind() {
    final uid = widget.uid;
    if (!_visible) {
      _unbind(uid);
      return;
    }
    if (_selection == null && uid != null && SocialService.validProfileUid(uid)) {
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

  void _changed() => setState(() => _replay = 0);
  void _preferencesChanged() => setState(_bind);

  @override
  void initState() {
    super.initState();
    _bind();
    _controller.settings.addListener(_preferencesChanged);
    ProfileDecorationFlags.nameplates.addListener(_preferencesChanged);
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
    }
    if (oldWidget.uid != widget.uid || oldWidget.inChat != widget.inChat) {
      _bind();
    }
  }

  @override
  void dispose() {
    _unbind(widget.uid);
    _controller.settings.removeListener(_preferencesChanged);
    ProfileDecorationFlags.nameplates.removeListener(_preferencesChanged);
    super.dispose();
  }

  Widget _identity(BuildContext context, BoxConstraints bounds) {
    final height = widget.stripHeight;
    final width = (height * CosmeticArt.nameplateAspect).clamp(0.0, bounds.maxWidth);
    final inset = height == 0
        ? (bounds.maxWidth * .22).clamp(0.0, 36.0)
        : width * .34;
    final content = Padding(
      // Nameplate art is physically right-aligned, including in RTL locales.
      padding: EdgeInsets.only(right: inset),
      child: widget.child,
    );
    if (height == 0) return content;
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: width, minHeight: height),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        heightFactor: 1,
        child: content,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prefs = _controller.preferences;
    final id = widget.previewId ?? _selection?.value;
    final flags = NChatSettings.instance;
    final visible = _visible;
    final decorated = visible && id != null && id.startsWith('nameplate_');
    final play =
        decorated &&
        widget.animate &&
        NChatPerformance.effectsTier(context) != NChatTier.lite &&
        !flags.flag('dataSaver') &&
        !flags.flag('simplifiedChat') &&
        !flags.flag('disableAnimations') &&
        flags.number('motionPercent') > 0 &&
        NChatPerformance.active(context) &&
        ModalRoute.isCurrentOf(context) != false &&
        !prefs.batterySaver &&
        !prefs.dataSaver &&
        !prefs.reduceMotion &&
        !AppAnimations.disabled(context);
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
      child: !decorated ? widget.child : LayoutBuilder(builder: _identity),
    );
  }
}

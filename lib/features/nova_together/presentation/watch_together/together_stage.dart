import 'dart:async';
import 'dart:math' as math;

import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/playback/caption_view.dart';
import 'package:kumaanime/features/content/playback/playback.dart';
import 'package:kumaanime/features/content/playback/selectors.dart';
import 'package:kumaanime/features/content/playback/session.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_call.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_downlink.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_participants.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart';
import 'package:kumaanime/features/player/player.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import '../../controllers/together_session.dart';
import '../../widgets/together_tile.dart';
import '../voice_room/room_controls.dart' show RoomMicrophone;
import 'together_catalog.dart';

part 'watch_controls.dart';
part 'watch_participants.dart';

class TogetherStage extends StatefulWidget {
  const TogetherStage({
    super.key,
    required this.call,
    required this.minimize,
    required this.participants,
    required this.share,
    required this.chat,
    this.invite,
    this.avatars = const {},
  });
  final RoomCall call;
  final VoidCallback minimize, participants, share, chat;
  final VoidCallback? invite;
  final Map<String, String> avatars;

  @override
  State<TogetherStage> createState() => _TogetherStageState();
}

class _TogetherStageState extends State<TogetherStage> {
  RoomCall get call => widget.call;
  TogetherSession get session => call.together;
  bool _show = true, _cinema = false, _people = true, _large = false;
  Timer? _timer;
  bool get _host =>
      call.ready && call.moderator && session.prepared && !session.busy;
  AppLocalizations get l => AppLocalizations.of(context);

  @override
  void initState() {
    super.initState();
    session.setVisible(true);
    _arm();
  }

  @override
  void dispose() {
    _timer?.cancel();
    session.setVisible(false);
    super.dispose();
  }

  void _arm() {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 4), () {
      if (!mounted || MediaQuery.accessibleNavigationOf(context) || !_show)
        return;
      if (!session.prepared || session.state?.playing != true) return;
      setState(() => _show = false);
    });
  }

  void _reveal() {
    if (!_show) setState(() => _show = true);
    _arm();
  }

  void _toggle() {
    setState(() => _show = !_show);
    if (_show) _arm();
  }

  void _cinemaMode() {
    setState(() {
      _cinema = !_cinema;
      _show = !_cinema;
    });
    if (_show) _arm();
  }

  void _togglePeople() => setState(() => _people = !_people);

  void _minimize() {
    unawaited(session.player?.controls.setFullscreen(false));
    widget.minimize();
  }

  Future<void> _camera() async {
    if (!await call.toggleCamera() && mounted && call.ready)
      AppNotification.error(l.ncActionFailed);
  }

  Future<void> _react() async {
    final value = await AppBottomSheet.show<RoomReaction>(
      context,
      title: l.spReact,
      child: Builder(
        builder: (context) => Wrap(
          alignment: WrapAlignment.spaceEvenly,
          children: [
            for (final reaction in RoomReaction.values)
              AppIconButton(
                icon: roomReaction(reaction, l).$1,
                tooltip: roomReaction(reaction, l).$2,
                onPressed: () => Navigator.pop(context, reaction),
              ),
          ],
        ),
      ),
    );
    if (value == null || !mounted || !call.ready) return;
    if (!await call.control(RoomCommand.reaction, reaction: value) &&
        mounted &&
        call.ready) {
      AppNotification.error(l.ncActionFailed);
    }
  }

  Future<void> _settings() async {
    final player = session.player;
    if (player == null) return;
    final menu = await AppBottomSheet.show<PlayerMenu>(
      context,
      title: l.ntWatchOptions,
      child: _WatchSettings(session, call),
    );
    if (menu != null &&
        mounted &&
        player == session.player &&
        session.prepared) {
      await player.showMenu(context, menu);
    }
  }

  Widget _problem(String failure) => Center(
    child: SingleChildScrollView(
      padding: AppSpacing.cardInsetsRoomy,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              playbackFailureMessage(l, failure),
              style: AppColors.dark.typography.body,
              textAlign: TextAlign.center,
            ),
          ),
          if (session.canRetry)
            AppButton.primary(
              icon: AppIcons.refresh,
              label: l.retry,
              onPressed: session.retry,
            ),
          AppButton.text(label: l.ntWatchReturn, onPressed: session.leave),
        ],
      ),
    ),
  );

  Widget _overlay(BuildContext context, CatalogSession? player) {
    final ready = session.prepared;
    if (ready &&
        session.state?.playing == true &&
        _show &&
        !(_timer?.isActive ?? false))
      _arm();
    final visible = _show || !ready;
    final full = player?.controls.fullscreen.value == true;
    final members = call.members;
    final showing = _people && !_cinema && ready;
    final error = session.failure;
    if (!showing) call.visibleFeeds = const [];
    return LayoutBuilder(
      builder: (context, box) {
        final narrow = box.maxWidth < 520;
        final short = box.maxHeight < 260;
        final rail = visible && !_cinema && box.maxHeight >= 220;
        final bottom = (rail ? 56.0 : 0.0) + (visible && ready ? 48.0 : 0.0);
        return Stack(
          fit: StackFit.expand,
          children: [
            if (ready && player != null)
              Padding(
                padding: EdgeInsets.only(bottom: bottom),
                child: CaptionLayer(player.captions, pip: false),
              ),
            if (ready)
              Semantics(
                button: true,
                label: l.ntWatchControls,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _toggle,
                  onDoubleTapDown: (details) {
                    final part = details.localPosition.dx / box.maxWidth;
                    if (!_host || (part > .33 && part < .67)) {
                      unawaited(player?.controls.toggleFullscreen());
                    } else {
                      _jump(part < .5 ? -10 : 10);
                    }
                  },
                  onDoubleTap: () => _reveal(),
                ),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 56, bottom: 56),
                child: _problem(error),
              )
            else if (!ready)
              Center(
                child: Semantics(
                  liveRegion: true,
                  label: l.ntWatchLoading,
                  child: const AppLoading(color: AppTokens.overlayIcon),
                ),
              )
            else if (session.countdown > 0)
              IgnorePointer(
                child: Center(
                  child: Semantics(
                    liveRegion: true,
                    child: CircleAvatar(
                      radius: 42,
                      backgroundColor: NChatTokens.mediaScrim,
                      child: Text(
                        '${session.countdown}',
                        style: AppColors.dark.typography.title,
                      ),
                    ),
                  ),
                ),
              )
            else if (player != null && !visible)
              IgnorePointer(
                child: ListenableBuilder(
                  listenable: player.controls,
                  builder: (_, _) => player.controls.snapshot.isBuffering
                      ? const Center(
                          child: AppLoading(color: AppTokens.overlayIcon),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            if (showing)
              _WatchParticipants(
                call: call,
                avatars: widget.avatars,
                large: _large,
                top: visible ? 56 : 8,
                toggleSize: () => setState(() => _large = !_large),
                hide: _togglePeople,
                participants: widget.participants,
              ),
            if (!_cinema && ready)
              _Reactions(call: call, members: members, top: visible ? 60 : 12),
            if (visible) ...[
              Align(
                alignment: Alignment.topCenter,
                child: _header(player, full, narrow),
              ),
              if (ready && player != null && session.countdown == 0)
                Padding(
                  padding: EdgeInsets.only(bottom: short && rail ? 48 : 0),
                  child: Center(child: _transport(narrow)),
                ),
              Align(
                alignment: Alignment.bottomCenter,
                child: ColoredBox(
                  color: NChatTokens.mediaScrim,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (ready && player != null)
                        _WatchProgress(session, enabled: _host),
                      if (rail) _rail(),
                    ],
                  ),
                ),
              ),
            ],
            if (_host && player != null)
              ValueListenableBuilder(
                valueListenable: player.controls.skipPrompt,
                builder: (context, prompt, _) => prompt == null
                    ? const SizedBox.shrink()
                    : Align(
                        alignment: Alignment.topRight,
                        child: Padding(
                          padding: EdgeInsets.only(
                            top: visible ? 56 : 8,
                            right: 8,
                          ),
                          child: FilledButton.tonal(
                            onPressed: () =>
                                session.seek(prompt.targetPosition),
                            child: Text(prompt.label),
                          ),
                        ),
                      ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: ListenableBuilder(
      listenable: call,
      builder: (context, _) {
        final player = session.player;
        if (!session.watching) return const SizedBox.shrink();
        return Listener(
          onPointerDown: (_) => _timer?.cancel(),
          onPointerUp: (_) => _arm(),
          onPointerCancel: (_) => _arm(),
          onPointerHover: (_) => _reveal(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (player != null && session.failure == null)
                Offstage(
                  offstage: !session.prepared,
                  child: _Surface(key: ObjectKey(player), player: player),
                ),
              SafeArea(
                child: player == null
                    ? _overlay(context, null)
                    : ValueListenableBuilder(
                        valueListenable: player.controls.fullscreen,
                        builder: (context, _, _) => _overlay(context, player),
                      ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _Surface extends StatefulWidget {
  const _Surface({super.key, required this.player});
  final CatalogSession player;

  @override
  State<_Surface> createState() => _SurfaceState();
}

class _SurfaceState extends State<_Surface> {
  late final _texture = widget.player.engine.buildVideoSurface(context);

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: _texture);
}

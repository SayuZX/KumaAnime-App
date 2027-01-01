import 'dart:async' show Timer;
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/music/playback.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/update/storage/resource_assets.dart';
import 'package:kumaanime/features/audio/audio_text.dart';
import 'package:kumaanime/features/audio/spatial_settings.dart';
import 'package:kumaanime/features/music/animations/music_player_route.dart';
import 'package:kumaanime/features/music/audio/music_volume_bar.dart';
import 'package:kumaanime/features/music/player/music_art_design.dart';
import 'package:kumaanime/features/music/player/music_seek_bar.dart';
import 'package:kumaanime/features/music/settings/music_settings.dart';
import 'package:kumaanime/features/music/widgets/music_play_glyph.dart';
import 'package:kumaanime/features/music/widgets/music_theme.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicAmbient.dart';
import 'package:kumaanime/ui/pages/music/musicDetailPages.dart';
import 'package:kumaanime/ui/pages/music/musicSheets.dart';
import 'package:kumaanime/ui/pages/music/trackWidgets.dart';
import 'package:kumaanime/ui/pages/settingPages/audio.dart'
    show openEqualizerPage;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

part 'musicPlayerPanes.dart';
part '../../../features/music/lyrics/synced_lines.dart';
part '../../../features/music/queue/queue_pane.dart';
part '../../../features/music/player/artwork.dart';
part '../../../features/music/player/favorite_button.dart';
part '../../../features/music/player/playback_pane.dart';
part '../../../features/music/player/player_gestures.dart';
part '../../../features/music/player/transport.dart';

enum _Pane { player, lyrics, queue }

class MusicFullPlayer extends StatefulWidget {
  const MusicFullPlayer({super.key});

  @override
  State<MusicFullPlayer> createState() => _MusicFullPlayerState();
}

class _MusicFullPlayerState extends State<MusicFullPlayer>
    with WidgetsBindingObserver {
  _Pane _pane = _Pane.player;
  MusicPlayerStyle? _lastStyle;
  bool _wasFailed = false;
  bool _foreground =
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  Animation<double>? _routeAnimation;
  late final MusicController _music = context.read<MusicController>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    final next = route is MusicPlayerRoute
        ? route.presentationAnimation
        : route?.animation;
    if (_routeAnimation != next) {
      _routeAnimation?.removeStatusListener(_routeChanged);
      _routeAnimation = next?..addStatusListener(_routeChanged);
    }
  }

  void _routeChanged(AnimationStatus status) {
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    setState(() => _foreground = foreground);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _routeAnimation?.removeStatusListener(_routeChanged);
    super.dispose();
  }

  void _select(_Pane pane) {
    if (_pane == pane) return;
    _music.preferences.feedback();
    setState(() => _pane = pane);
  }

  void _openQueue() => _select(_Pane.queue);

  @override
  Widget build(BuildContext context) {
    final music = _music;
    final (track, style, background, failed) = context.select(
      (MusicController m) =>
          (m.current, m.playerStyle, m.backgroundStyle, m.failed),
    );
    final isCurrent = ModalRoute.isCurrentOf(context) ?? true;
    if (track == null) {
      if (isCurrent) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              music.current == null &&
              ModalRoute.isCurrentOf(context) == true) {
            Navigator.of(context).maybePop();
          }
        });
      }
      return const SizedBox.shrink();
    }
    if (_lastStyle != style) {
      if (style == MusicPlayerStyle.lyricsFirst) {
        _pane = _Pane.lyrics;
      } else if (_lastStyle == MusicPlayerStyle.lyricsFirst) {
        _pane = _Pane.player;
      }
      _lastStyle = style;
    }
    if (failed && !_wasFailed) _pane = _Pane.player;
    _wasFailed = failed;
    final visible =
        _foreground &&
        isCurrent &&
        !(ModalRoute.of(context)?.offstage ?? false) &&
        (_routeAnimation?.isCompleted ?? true);
    return MusicTheme(
      music: music,
      amoled: background == MusicBackgroundStyle.amoled,
      child: Builder(
        builder: (context) {
          final colors = context.appColors;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: colors.isDark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
            child: Scaffold(
              backgroundColor: colors.background,
              body: Stack(
                fit: StackFit.expand,
                children: [
                  _Backdrop(music, track, visible: visible),
                  if (!colors.isAmoled &&
                      background != MusicBackgroundStyle.amoled &&
                      !MediaQuery.highContrastOf(context))
                    if (ResourceScope.file('music', 'player.webp')
                        case final artwork?)
                      IgnorePointer(
                        child: Image.file(
                          artwork,
                          fit: BoxFit.cover,
                          cacheWidth: 1080,
                          opacity: const AlwaysStoppedAnimation(.12),
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                  if (background != MusicBackgroundStyle.amoled &&
                      !colors.isAmoled &&
                      !MediaQuery.highContrastOf(context))
                    IgnorePointer(
                      child: AnimatedContainer(
                        duration: AppAnimations.disabled(context)
                            ? Duration.zero
                            : AppAnimations.normal,
                        curve: AppAnimations.curve,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              colors.background.withValues(
                                alpha: _pane == _Pane.player ? 0 : .24,
                              ),
                              colors.background.withValues(
                                alpha: _pane == _Pane.player ? .06 : .36,
                              ),
                              colors.background.withValues(alpha: .42),
                            ],
                            stops: const [0, .5, 1],
                          ),
                        ),
                      ),
                    ),
                  SafeArea(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1180),
                        child: Column(
                          children: [
                            _PlayerGestures(
                              music: music,
                              openQueue: _openQueue,
                              child: _TopBar(track),
                            ),
                            Expanded(
                              child: ListenableBuilder(
                                listenable: music.preferences,
                                builder: (_, _) => LayoutBuilder(
                                  builder: (context, bounds) =>
                                      _content(context, bounds, track),
                                ),
                              ),
                            ),
                            _PaneBar(_pane, _select),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _content(
    BuildContext context,
    BoxConstraints bounds,
    MusicTrack track,
  ) {
    final wide = bounds.maxWidth >= 600 && bounds.maxWidth > bounds.maxHeight;
    final edge =
        !wide &&
        _music.playerStyle.supportsFullBleed &&
        _music.preferences.fullBleed;
    final pane = switch (_pane) {
      _Pane.player => _PlaybackPane(
        _music,
        track,
        edge: edge,
        lyrics: () => _select(_Pane.lyrics),
        openQueue: _openQueue,
      ),
      _Pane.lyrics => _ListeningPane(
        music: _music,
        track: track,
        onCover: () => _select(_Pane.player),
      ),
      _Pane.queue => _QueuePane(_music, key: ValueKey(track.isYouTube)),
    };
    final reduce = AppAnimations.disabled(context);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: wide && _pane == _Pane.player
              ? 980
              : edge
              ? bounds.maxWidth
              : 580,
        ),
        child: ClipRect(
          child: TweenAnimationBuilder<double>(
            key: ValueKey(_pane),
            tween: Tween(
              begin: reduce || _routeAnimation?.isCompleted != true ? 1.0 : 0.0,
              end: 1,
            ),
            duration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 420),
            curve: const Cubic(.2, 0, 0, 1),
            child: pane,
            builder: (context, value, child) => Transform.translate(
              offset: Offset(
                0,
                (_pane == _Pane.player ? -12 : 24) * (1 - value),
              ),
              child: Opacity(opacity: value, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _Backdrop extends StatelessWidget {
  const _Backdrop(this.music, this.track, {required this.visible});
  final MusicController music;
  final MusicTrack track;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final playing = context.select((MusicController m) => m.playing);
    final prefs = music.preferences;
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) => MeshAmbientBackground(
        style: music.backgroundStyle,
        artUrl: prefs.dynamicColors ? track.art : '',
        fallback: prefs.dynamicColors && track.isNative
            ? musicCoverColors(context.appColors, track)
            : null,
        animate: prefs.animatedBackground,
        playing: visible && playing,
        blur: prefs.blur,
      ),
    );
  }
}

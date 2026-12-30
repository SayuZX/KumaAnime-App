import 'dart:async';

import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/music/animations/music_player_route.dart';
import 'package:kumaanime/features/music/mini_player/mini_player_bar.dart';
import 'package:kumaanime/features/music/widgets/music_theme.dart';
import 'package:kumaanime/ui/pages/music/musicFullPlayer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class MusicMiniPlayer extends StatefulWidget {
  const MusicMiniPlayer({super.key});

  static const docked = Padding(
    padding: EdgeInsets.only(bottom: AppSpacing.sm),
    child: MusicMiniPlayer(),
  );

  @override
  State<MusicMiniPlayer> createState() => _MusicMiniPlayerState();
}

class _MusicMiniPlayerState extends State<MusicMiniPlayer> {
  static final _routes = Expando<MusicPlayerRoute>();
  final _surface = GlobalKey();
  Animation<double> _opacity = kAlwaysCompleteAnimation;

  void _handoff(MusicPlayerRoute? route) {
    final animation = route?.presentationAnimation;
    setState(() {
      _opacity = animation == null
          ? kAlwaysCompleteAnimation
          : animation.drive(
              Tween<double>(
                begin: 1,
                end: 0,
              ).chain(CurveTween(curve: const Interval(0, .32))),
            );
    });
  }

  void _openPlayer(double velocity) {
    final music = context.read<MusicController>();
    if (music.current == null) return;
    final existing = _routes[music];
    if (music.needsVideoPresentation) music.videoPresented();
    if (existing?.isCurrent == true) return;
    final route = MusicPlayerRoute(
      music: music,
      mini: _surface,
      openingVelocity: velocity,
      reducedMotion: AppAnimations.disabled(context),
      pageBuilder: (_, _, _) => ChangeNotifierProvider.value(
        value: music,
        child: PopScope<void>(
          onPopInvokedWithResult: (didPop, _) {
            // Also cancel a presentation closed before its first frame, when
            // there is no mounted WebView yet to detach the transport.
            if (didPop) music.hideVideo(music.videoRequest);
          },
          child: const MusicFullPlayer(),
        ),
      ),
    );
    _routes[music] = route;
    unawaited(Navigator.of(context, rootNavigator: true).push(route));
    _handoff(route);
    unawaited(
      route.completed.whenComplete(() {
        if (_routes[music] != route) return;
        // A track chosen from an artist page can open another player. Keep
        // the dock tied to the first one when returning through that stack.
        final previous = existing?.isActive == true ? existing : null;
        _routes[music] = previous;
        if (mounted && context.read<MusicController>() == music) {
          _handoff(previous);
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    final (track, request, present) = context.select(
      (MusicController m) =>
          (m.current, m.videoRequest, m.needsVideoPresentation),
    );
    if (track == null) return const SizedBox.shrink();
    if (present) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            request != music.videoRequest ||
            !music.needsVideoPresentation) {
          return;
        }
        if (WidgetsBinding.instance.lifecycleState !=
            AppLifecycleState.resumed) {
          music.hideVideo(request);
          return;
        }
        _openPlayer(0);
      });
    }
    return SafeArea(
      top: false,
      bottom: false,
      child: MusicTheme(
        music: music,
        child: FadeTransition(
          opacity: _opacity,
          child: MiniPlayerBar(
            surface: _surface,
            track: track,
            onExpand: _openPlayer,
          ),
        ),
      ),
    );
  }
}

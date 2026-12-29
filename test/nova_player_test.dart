import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/features/player/player.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:material_ui/material_ui.dart';

class FakeNovaPlaybackEngine implements NovaPlaybackEngine {
  FakeNovaPlaybackEngine({
    NovaPlaybackSnapshot initial = const NovaPlaybackSnapshot(
      status: NovaPlaybackStatus.playing,
      position: Duration(seconds: 30),
      duration: Duration(minutes: 24),
      buffered: Duration(minutes: 2),
      isInitialized: true,
    ),
    this.supportsPip = true,
  }) : _snapshot = ValueNotifier<NovaPlaybackSnapshot>(initial);

  final ValueNotifier<NovaPlaybackSnapshot> _snapshot;

  @override
  final bool supportsPip;

  @override
  String get engineName => 'fake';

  @override
  ValueListenable<NovaPlaybackSnapshot> get snapshot => _snapshot;

  int loadCalls = 0;
  int playCalls = 0;
  int pauseCalls = 0;
  int surfaceBuilds = 0;
  Duration? lastSeek;
  double? lastSpeed;
  NovaQualityOption? lastQuality;
  bool disposed = false;

  void emit(NovaPlaybackSnapshot next) {
    if (!disposed) _snapshot.value = next;
  }

  @override
  Future<void> load(NovaMediaSource source) async {
    loadCalls++;
    emit(
      _snapshot.value.copyWith(
        status: NovaPlaybackStatus.playing,
        isInitialized: true,
        position: Duration.zero,
        clearError: true,
      ),
    );
  }

  @override
  Future<void> play() async {
    playCalls++;
    emit(_snapshot.value.copyWith(status: NovaPlaybackStatus.playing));
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    emit(_snapshot.value.copyWith(status: NovaPlaybackStatus.paused));
  }

  @override
  Future<void> seekTo(Duration position) async {
    lastSeek = position;
    emit(_snapshot.value.copyWith(position: position));
  }

  @override
  Future<void> setSpeed(double speed) async {
    lastSpeed = speed;
    emit(_snapshot.value.copyWith(speed: speed));
  }

  @override
  Future<void> setVolume(double volume) async {
    emit(_snapshot.value.copyWith(volume: volume));
  }

  @override
  Future<void> setFit(NovaVideoFit fit) async {
    emit(_snapshot.value.copyWith(fit: fit));
  }

  @override
  Future<void> setQuality(NovaQualityOption option) async {
    lastQuality = option;
  }

  @override
  Future<void> setPip(bool enabled) async {
    emit(_snapshot.value.copyWith(isPip: enabled));
  }

  @override
  Widget buildVideoSurface(BuildContext context) {
    surfaceBuilds++;
    return const ColoredBox(
      key: ValueKey('fake-video-surface'),
      color: Color(0xFF06080C),
    );
  }

  @override
  Future<void> dispose() async {
    if (disposed) return;
    disposed = true;
    _snapshot.dispose();
  }
}

Widget _wrapViewport(Widget child) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    theme: ThemeData.dark(useMaterial3: true),
    home: Scaffold(body: SizedBox(width: 800, height: 450, child: child)),
  );
}

NovaPlayerController _makeController(
  FakeNovaPlaybackEngine engine, {
  Duration? resumePosition,
  Future<bool> Function()? onFallbackServer,
  Future<void> Function(NovaEpisodeItem)? onSelectEpisode,
  Future<void> Function(NovaServerOption)? onSelectServer,
}) {
  return NovaPlayerController(
    engine: engine,
    source: const NovaMediaSource(
      url: 'https://example.com/ep1.m3u8',
      title: 'Frieren: Beyond Journey\'s End',
      subtitle: 'Episode 1 · The Journey\'s End',
      episodeIndex: 0,
      episodeNumber: 1,
      totalEpisodes: 2,
      qualityLabel: '1080p',
      serverLabel: 'Nova CDN',
    ),
    qualities: const [
      NovaQualityOption(id: 'auto', label: 'Auto', isAuto: true),
      NovaQualityOption(
        id: '1080',
        label: '1080p',
        width: 1920,
        height: 1080,
        bitrate: 4500000,
        isSelected: true,
      ),
      NovaQualityOption(
        id: '720',
        label: '720p',
        width: 1280,
        height: 720,
        bitrate: 2200000,
      ),
    ],
    servers: const [
      NovaServerOption(
        id: 'srv1',
        name: 'Nova CDN',
        provider: 'Primary',
        quality: '1080p',
        isSelected: true,
      ),
      NovaServerOption(
        id: 'srv2',
        name: 'Backup HLS',
        provider: 'Mirror',
        quality: '1080p',
      ),
    ],
    episodes: const [
      NovaEpisodeItem(
        index: 0,
        number: 1,
        title: 'The Journey\'s End',
        isCurrent: true,
      ),
      NovaEpisodeItem(
        index: 1,
        number: 2,
        title: 'It Didn\'t Have to Be Magic...',
      ),
    ],
    subtitles: const [
      NovaSubtitleTrack(id: 'off', label: 'Off', isOff: true),
      NovaSubtitleTrack(
        id: 'en',
        label: 'English',
        language: 'en',
        isSelected: true,
      ),
      NovaSubtitleTrack(id: 'id', label: 'Indonesian', language: 'id'),
    ],
    resumePosition: resumePosition,
    orientationService: PipOrientationService(enablePlatformCalls: false),
    onFallbackServer: onFallbackServer,
    onSelectEpisode: onSelectEpisode,
    onSelectServer: onSelectServer,
  );
}

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
    appTheme = AppColors.dark;
  });

  group('NovaPlayerController business logic', () {
    testWidgets(
      'manual seek or scrubbing during autoplay stays on the selected episode',
      (tester) async {
        final engine = FakeNovaPlaybackEngine();
        var switches = 0;
        final ctrl = _makeController(
          engine,
          onSelectEpisode: (_) async {
            switches++;
          },
        );
        addTearDown(() async {
          ctrl.dispose();
          await engine.dispose();
        });
        ctrl.startNextEpisodeCountdown(seconds: 1);
        await ctrl.seekTo(const Duration(minutes: 7));
        await tester.pump(const Duration(seconds: 2));
        expect(engine.lastSeek, const Duration(minutes: 7));
        expect(switches, 0);
        ctrl.startNextEpisodeCountdown(seconds: 1);
        ctrl.beginScrub(const Duration(seconds: 20));
        await tester.pump(const Duration(seconds: 2));
        expect(ctrl.timeline.value.isScrubbing, isTrue);
        expect(switches, 0);
      },
    );

    test(
      'call interrupts active video but does not undo a user seek',
      () async {
        final engine = FakeNovaPlaybackEngine();
        final ctrl = _makeController(engine);
        addTearDown(() async {
          ctrl.dispose();
          await engine.dispose();
        });
        final sessions = AudioSessionManager.instance;
        final call = (await sessions.acquire(AudioUse.call))!;
        addTearDown(call.release);
        expect(ctrl.snapshot.isPlaying, isFalse);
        await call.release();
        expect(ctrl.snapshot.isPlaying, isTrue);
        final next = (await sessions.acquire(AudioUse.call))!;
        addTearDown(next.release);
        await ctrl.seekTo(const Duration(seconds: 42));
        await next.release();
        expect(ctrl.snapshot.isPlaying, isFalse);
        expect(ctrl.snapshot.position, const Duration(seconds: 42));
      },
    );
    test(
      'restores resume position on init and handles lifecycle pause/resume',
      () async {
        final engine = FakeNovaPlaybackEngine(
          initial: const NovaPlaybackSnapshot(
            status: NovaPlaybackStatus.playing,
            position: Duration.zero,
            duration: Duration(minutes: 24),
            isInitialized: true,
          ),
        );
        final ctrl = _makeController(
          engine,
          resumePosition: const Duration(minutes: 5, seconds: 20),
        );

        expect(engine.lastSeek, const Duration(minutes: 5, seconds: 20));

        await ctrl.handleLifecycleState(AppLifecycleState.paused);
        expect(engine.pauseCalls, 1);
        expect(ctrl.snapshot.isPlaying, isFalse);

        await ctrl.handleLifecycleState(AppLifecycleState.resumed);
        expect(engine.playCalls, 1);
        expect(ctrl.snapshot.isPlaying, isTrue);

        ctrl.dispose();
        await engine.dispose();
      },
    );

    test(
      'accumulates double-tap seek deltas and restores speed after hold',
      () async {
        final engine = FakeNovaPlaybackEngine();
        final ctrl = _makeController(engine);

        await ctrl.seekRelative(10);
        await ctrl.seekRelative(10);
        expect(ctrl.seekFeedback.value.visible, isTrue);
        expect(ctrl.seekFeedback.value.totalSeconds, 20);
        expect(engine.lastSeek, const Duration(seconds: 50));

        await ctrl.setSpeed(1.25);
        await ctrl.startSpeedHold(boostSpeed: 2.0);
        expect(ctrl.snapshot.speed, 2.0);
        expect(ctrl.gestureHud.value.kind, NovaGestureHudKind.speed);

        await ctrl.endSpeedHold();
        expect(ctrl.snapshot.speed, 1.25);
        expect(ctrl.gestureHud.value.visible, isFalse);

        ctrl.dispose();
        await engine.dispose();
      },
    );

    testWidgets(
      'a failed stall retry reaches fallback and a reset cancels stale retry work',
      (tester) async {
        var attempts = 0;
        var switches = 0;
        final recovery = PlaybackRecoveryService(
          maxRetries: 1,
          stallTimeout: const Duration(seconds: 2),
          baseBackoff: const Duration(milliseconds: 100),
          onRetry: (_) async {
            ++attempts;
            throw StateError('No response');
          },
          onFallbackServer: () async {
            ++switches;
            return true;
          },
        );
        addTearDown(recovery.dispose);
        recovery.trackBuffering(true, hasAlternativeServer: true);
        await tester.pump(const Duration(seconds: 2));
        expect(recovery.state.value.isRecovering, isTrue);
        await tester.pump(const Duration(milliseconds: 101));
        expect(attempts, 1);
        expect(switches, 1);
        expect(recovery.state.value.isRecovering, isFalse);
        await recovery.handleFailure('Network disconnected');
        recovery.reset();
        await tester.pump(const Duration(seconds: 1));
        expect(attempts, 1);
      },
    );

    test(
      'executes automatic retry and falls back to backup server when exhausted',
      () async {
        final engine = FakeNovaPlaybackEngine();
        int retries = 0;
        bool fellBack = false;

        final recovery = PlaybackRecoveryService(
          maxRetries: 2,
          baseBackoff: const Duration(milliseconds: 5),
          onRetry: (_) async => retries++,
          onFallbackServer: () async {
            fellBack = true;
            return true;
          },
        );

        await recovery.handleFailure('403', hasAlternativeServer: true);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(retries, 1);

        await recovery.handleFailure('403', hasAlternativeServer: true);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(retries, 2);

        // 3rd failure exhausts maxRetries=2 -> triggers server fallback
        await recovery.handleFailure('403', hasAlternativeServer: true);
        expect(fellBack, isTrue);
        expect(recovery.state.value.hasFatalError, isFalse);

        recovery.dispose();
        await engine.dispose();
      },
    );
  });

  group('NovaPlayerViewport widget & integration flow tests', () {
    testWidgets(
      'transport stays centered and corner actions respect safe insets across size changes',
      (tester) async {
        final engine = FakeNovaPlaybackEngine();
        final ctrl = _makeController(engine);
        addTearDown(() async {
          ctrl.dispose();
          await engine.dispose();
        });
        for (final size in const [
          Size(240, 135),
          Size(375, 210),
          Size(800, 450),
          Size(375, 590),
        ]) {
          final padding = size.width > 600
              ? const EdgeInsets.fromLTRB(48, 12, 18, 22)
              : EdgeInsets.zero;
          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              home: Scaffold(
                body: SizedBox.fromSize(
                  size: size,
                  child: MediaQuery(
                    data: MediaQueryData(
                      size: size,
                      padding: padding,
                      disableAnimations: true,
                      textScaler: const TextScaler.linear(2),
                    ),
                    child: NovaPlayerViewport(controller: ctrl),
                  ),
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          expect(
            tester.getCenter(find.byTooltip('Pause')),
            size.center(Offset.zero),
          );
          final minimize = tester.getRect(find.byTooltip('Minimize'));
          final fullscreen = tester.getRect(find.byTooltip('Fullscreen'));
          expect(
            minimize.left,
            inInclusiveRange(padding.left, padding.left + 20),
          );
          expect(minimize.top, inInclusiveRange(padding.top, padding.top + 12));
          expect(
            size.width - fullscreen.right,
            inInclusiveRange(padding.right, padding.right + 20),
          );
          expect(
            size.height - fullscreen.bottom,
            inInclusiveRange(padding.bottom, padding.bottom + 12),
          );
          await tester.tap(find.byTooltip('Fullscreen'));
          await tester.pump();
          expect(ctrl.fullscreen.value, isTrue);
          await tester.tap(find.byTooltip('Minimize'));
          await tester.pump();
          expect(ctrl.fullscreen.value, isFalse);
        }
        await ctrl.togglePip();
        await tester.pump();
        expect(find.byTooltip('Fullscreen'), findsNothing);
        expect(
          find.byKey(const ValueKey('fake-video-surface')),
          findsOneWidget,
        );
        await ctrl.togglePip();
        await tester.pump();
        expect(find.byTooltip('Fullscreen'), findsOneWidget);
      },
    );

    testWidgets(
      'auto-hide waits for playback, buffering and active scrub; dragging cancels cleanly',
      (tester) async {
        final engine = FakeNovaPlaybackEngine();
        final ctrl = _makeController(engine);
        addTearDown(() async {
          ctrl.dispose();
          await engine.dispose();
        });
        await tester.pumpWidget(
          _wrapViewport(NovaPlayerViewport(controller: ctrl)),
        );
        await tester.pump(const Duration(seconds: 3));
        engine.emit(
          ctrl.snapshot.copyWith(status: NovaPlaybackStatus.buffering),
        );
        await tester.pump(const Duration(seconds: 5));
        expect(ctrl.controlsVisible.value, isTrue);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        await tester.tap(find.byTooltip('Pause'));
        await tester.pump(const Duration(seconds: 5));
        expect(ctrl.controlsVisible.value, isTrue);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        await engine.play();
        await tester.pump();
        final gesture = await tester.startGesture(const Offset(95, 140));
        await gesture.moveBy(const Offset(80, 0));
        await tester.pump(const Duration(seconds: 6));
        expect(ctrl.timeline.value.isScrubbing, isTrue);
        expect(ctrl.controlsVisible.value, isTrue);
        await gesture.cancel();
        await tester.pump();
        expect(ctrl.timeline.value.isScrubbing, isFalse);
        expect(engine.lastSeek, isNull);
        await tester.pump(const Duration(seconds: 5));
        expect(ctrl.controlsVisible.value, isFalse);
        await tester.dragFrom(const Offset(95, 140), const Offset(200, 0));
        await tester.pump();
        expect(engine.lastSeek, const Duration(minutes: 1));
        await tester.dragFrom(const Offset(95, 140), const Offset(0, 60));
        await tester.pump();
        expect(ctrl.brightness, lessThan(.7));
        await tester.dragFrom(const Offset(700, 140), const Offset(0, 60));
        await tester.pump();
        expect(ctrl.snapshot.volume, lessThan(1));
        await tester.pump(const Duration(seconds: 1));
        expect(ctrl.gestureHud.value.visible, isFalse);
      },
    );
    testWidgets(
      'renders Nova cinematic controls, handles play/pause, lock/unlock, sheets, skip pill, and next-episode card',
      (tester) async {
        final engine = FakeNovaPlaybackEngine();
        NovaEpisodeItem? selectedEpisode;
        NovaServerOption? selectedServer;
        final ctrl = _makeController(
          engine,
          onSelectEpisode: (ep) async => selectedEpisode = ep,
          onSelectServer: (s) async => selectedServer = s,
        );
        addTearDown(() async {
          ctrl.dispose();
          await engine.dispose();
        });

        await tester.pumpWidget(
          _wrapViewport(NovaPlayerViewport(controller: ctrl)),
        );

        // Top title, quality pill, speed pill, subtitles pill visible
        expect(find.text("Frieren: Beyond Journey's End"), findsOneWidget);
        expect(find.text('1080p'), findsOneWidget);
        expect(find.text('1x'), findsOneWidget);
        expect(find.text('Subtitles'), findsOneWidget);

        // Toggle Play -> Pause
        await tester.tap(find.byTooltip('Pause'));
        await tester.pumpAndSettle();
        expect(engine.pauseCalls, 1);
        expect(find.byTooltip('Play'), findsOneWidget);

        // Open Quality sheet and pick 720p
        await tester.tap(find.text('1080p'));
        await tester.pumpAndSettle();
        expect(find.text('Video Quality'), findsOneWidget);
        await tester.tap(find.text('720p'));
        await tester.pumpAndSettle();
        expect(engine.lastQuality?.label, '720p');
        expect(find.text('720p'), findsOneWidget);

        // Open Speed sheet and pick 1.5x
        await tester.tap(find.text('1x'));
        await tester.pumpAndSettle();
        expect(find.text('Playback Speed'), findsOneWidget);
        await tester.tap(find.text('1.5x'));
        await tester.pumpAndSettle();
        expect(engine.lastSpeed, 1.5);

        // Open Server sheet and switch server
        await tester.tap(find.text('Nova CDN'));
        await tester.pumpAndSettle();
        expect(find.text('Streaming Server'), findsOneWidget);
        await tester.tap(find.text('Backup HLS'));
        await tester.pumpAndSettle();
        expect(selectedServer?.id, 'srv2');

        // Open Subtitle customization sheet and adjust sync offset
        await tester.tap(find.text('Subtitles'));
        await tester.pumpAndSettle();
        expect(find.text('Nova Cinema Subtitles'), findsOneWidget);
        await tester.ensureVisible(find.text('+0.1s'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('+0.1s'));
        await tester.pump();
        expect(ctrl.subtitleStyle.timeOffsetMs, 100);
        Navigator.of(tester.element(find.text('Nova Cinema Subtitles'))).pop();
        await tester.pumpAndSettle();

        // Open Episodes sheet and select Episode 2
        await tester.tap(find.text('Episodes'));
        await tester.pumpAndSettle();
        await tester.tap(find.text("It Didn't Have to Be Magic..."));
        await tester.pumpAndSettle();
        expect(selectedEpisode?.number, 2);

        // Lock controls -> shows Unlock pill, hides transport
        await tester.tap(find.byTooltip('Lock controls'));
        await tester.pumpAndSettle();
        expect(find.text('Unlock'), findsOneWidget);
        await tester.tap(find.text('Unlock'));
        await tester.pumpAndSettle();
        expect(find.text('Unlock'), findsNothing);

        // Skip Intro prompt executes seek
        ctrl.updateCatalog(
          skipPrompt: const NovaSkipPrompt(
            label: 'Skip Intro',
            targetPosition: Duration(seconds: 120),
            kind: NovaSkipKind.intro,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Skip Intro'), findsOneWidget);
        await tester.tap(find.text('Skip Intro'));
        await tester.pumpAndSettle();
        expect(engine.lastSeek, const Duration(seconds: 120));

        // Next episode countdown card cancel flow
        ctrl.startNextEpisodeCountdown(seconds: 5);
        await tester.pump();
        expect(find.text('UP NEXT IN 5S'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(ctrl.nextEpisode.value.visible, isFalse);
      },
    );

    testWidgets(
      '60fps timeline ticks isolate rebuilds to NovaProgressBar without rebuilding video surface',
      (tester) async {
        final engine = FakeNovaPlaybackEngine();
        final ctrl = _makeController(engine);
        addTearDown(() async {
          ctrl.dispose();
          await engine.dispose();
        });

        await tester.pumpWidget(
          _wrapViewport(NovaPlayerViewport(controller: ctrl)),
        );
        expect(engine.surfaceBuilds, 1);

        // Simulate 60 consecutive frames of playback position updates.
        for (int i = 1; i <= 60; i++) {
          engine.emit(
            engine.snapshot.value.copyWith(position: Duration(seconds: 30 + i)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }

        // Video surface was NEVER rebuilt across 60 timeline frames!
        expect(engine.surfaceBuilds, 1);
        expect(find.text('01:30'), findsOneWidget);
      },
    );
  });
}

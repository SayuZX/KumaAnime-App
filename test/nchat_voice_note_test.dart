import 'dart:async';

import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/audio/microphone_levels.dart';
import 'package:record/record.dart' show Amplitude;
import 'package:kumaanime/core/messages/voiceNotePlayer.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/voiceNoteRecorder.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/widgets/chat_composer.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/voice_notes/recording_strip.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/voice_notes/recording_controller.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/voice_notes/voice_queue.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/voice_notes/waveform.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class _Microphone extends Fake implements VoiceNoteRecorder {
  _Microphone({this.permission, this.released});
  final Completer<void>? released;
  final Completer<VoiceRecordStart>? permission;
  @override
  final levels = ValueNotifier<int>(0);
  @override
  final samples = <int>[20, 81, 54];
  @override
  int get elapsedMs => 2100;
  @override
  bool active = false;
  @override
  bool paused = false;
  bool cancelled = false;

  @override
  Future<VoiceRecordStart> start() async {
    final result = await permission?.future ?? VoiceRecordStart.started;
    active = !cancelled && result == VoiceRecordStart.started;
    return active ? result : VoiceRecordStart.cancelled;
  }

  @override
  void cancelPending() => cancelled = true;

  @override
  Future<void> cancel() async {
    cancelled = true;
    await released?.future;
    active = false;
  }

  @override
  Future<bool> setPaused(bool value) async {
    paused = value;
    return true;
  }

  @override
  Future<VoiceNoteTake?> stop() async {
    if (cancelled || !active) return null;
    active = false;
    return VoiceNoteTake(
      path: 'take.m4a',
      durationMs: elapsedMs,
      waveform: VoiceNoteRecorder.downsample(samples),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // A preview and the non-widget download tests share one playback queue.
  // Create it outside the widget test's fake clock.
  setUpAll(() => VoiceNotePlayer.instance.stop());
  testWidgets('slide cancels, lock survives release and preview sends once', (
    tester,
  ) async {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1);
    appTheme = AppColors.dark;
    final input = TextEditingController();
    addTearDown(input.dispose);
    final permission = Completer<VoiceRecordStart>();
    final devices = <_Microphone>[
      _Microphone(permission: permission),
      _Microphone(),
      _Microphone(),
    ];
    for (final device in devices) {
      addTearDown(device.levels.dispose);
    }
    var next = 0;
    final activity = <bool>[];
    final errors = <String>[];
    final sent = <VoiceNoteTake>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(appTheme),
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 320,
              child: NChatMessageComposer(
                controller: input,
                hint: 'Message',
                onSend: (_) => fail('Voice notes are not sent as text'),
                onRecording: activity.add,
                onVoiceNote: sent.add,
                onVoiceFailed: errors.add,
                haptics: false,
                createRecorder: ({required onInterrupted, required onPause}) =>
                    devices[next++],
              ),
            ),
          ),
        ),
      ),
    );
    Future<TestGesture> hold() async {
      final mic = find.byType(NChatVoiceRecorder);
      final gesture = await tester.startGesture(tester.getCenter(mic));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 1));
      await tester.pump();
      return gesture;
    }

    final pending = await hold();
    await pending.up();
    permission.complete(VoiceRecordStart.started);
    await tester.pumpAndSettle();
    expect(devices.first.cancelled, isTrue);
    expect(activity, isEmpty);
    expect(sent, isEmpty);

    final cancel = await hold();
    expect(find.text('Slide up to lock, or across to cancel'), findsOneWidget);
    await cancel.moveBy(const Offset(-90, 0));
    await tester.pump();
    expect(find.text('Release to cancel'), findsOneWidget);
    await cancel.up();
    await tester.pumpAndSettle();
    expect(devices[1].cancelled, isTrue);
    expect(errors, isEmpty, reason: 'Cancelling is not a microphone failure');
    expect(sent, isEmpty);
    expect(find.byType(TextField), findsOneWidget);

    final lock = await hold();
    await lock.moveBy(const Offset(0, -90));
    await tester.pump();
    await lock.up();
    await tester.pump(const Duration(milliseconds: 350));
    final recording = devices.last;
    expect(recording.active, isTrue);
    recording.samples.add(93);
    recording.levels.value++;
    await tester.pump();
    final wave = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is VoiceWavePainter,
    );
    final painter = tester.widget<CustomPaint>(wave).painter as VoiceWavePainter;
    expect(painter.samples.last, 93);
    await tester.tap(find.byTooltip('Pause recording'));
    await tester.pump();
    expect(recording.paused, isTrue);
    await tester.tap(find.byTooltip('Resume recording'));
    await tester.pump();
    await tester.tap(find.byTooltip('Stop and preview'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    expect(find.byType(VoiceWaveform), findsOneWidget);
    await tester.tap(find.byTooltip('Send voice note'));
    await tester.pumpAndSettle();
    expect(sent.single.durationMs, 2100);
    expect(sent.single.waveform, [20, 81, 54, 93]);
    expect(activity, [true, false, true, false, true, false]);
    expect(find.byType(TextField), findsOneWidget);
  });
  test('immediate re-record waits until the previous native microphone is released', () async {
    final release = Completer<void>();
    final first = _Microphone(released: release);
    final second = _Microphone();
    final queue = [first, second];
    final controller = NChatRecordingController(
      onSend: (_) => fail('cancelled take was sent'),
      onProblem: (issue) => fail('unexpected $issue'),
      onRecording: (_) {},
      haptics: () => false,
      createRecorder: ({required onInterrupted, required onPause}) => queue.removeAt(0),
    );
    addTearDown(controller.dispose);
    await controller.start(hold: false);
    final cancel = controller.discard();
    final shortHold = controller.start(hold: true);
    controller.release();
    final restart = controller.start(hold: false);
    await pumpEventQueue();
    expect(first.active, isTrue);
    expect(second.active, isFalse);
    release.complete();
    await cancel;
    await shortHold;
    await restart;
    expect(controller.holding, isFalse);
    expect(first.active, isFalse);
    expect(second.active, isTrue);
    await controller.discard();
  });

  test(
    'slide-to-cancel follows reading direction and ignores incidental motion',
    () {
      expect(
        voiceGesture(const Offset(-76, -4), TextDirection.ltr),
        VoiceGesture.cancel,
      );
      expect(
        voiceGesture(const Offset(-76, -4), TextDirection.rtl),
        VoiceGesture.hold,
      );
      expect(
        voiceGesture(const Offset(76, -4), TextDirection.rtl),
        VoiceGesture.cancel,
      );
      expect(
        voiceGesture(const Offset(-32, -44), TextDirection.ltr),
        VoiceGesture.hold,
      );
      expect(
        voiceGesture(const Offset(-76, -94), TextDirection.ltr),
        VoiceGesture.lock,
      );
    },
  );

  testWidgets(
    'slow microphone reads never backlog controls or emit after cancel',
    (tester) async {
      const sample = Duration(milliseconds: 90);
      final reads = <Completer<Amplitude>>[];
      final levels = <double>[];
      final meter = microphoneLevels(() {
        final read = Completer<Amplitude>();
        reads.add(read);
        return read.future;
      }, interval: sample).listen((level) => levels.add(level.current));
      await tester.pump(const Duration(seconds: 2));
      expect(reads, hasLength(1));
      reads.first.complete(Amplitude(current: -18, max: -8));
      await tester.pump();
      expect(levels, [-18]);
      meter.pause();
      await tester.pump(const Duration(seconds: 1));
      expect(reads, hasLength(1));
      meter.resume();
      await tester.pump(sample);
      expect(reads, hasLength(2));
      // Stream.periodic cancels its timer in the SDK's root zone. A pending
      // device read must not delay that cancellation or publish after it.
      await tester.runAsync(
        () => meter.cancel().timeout(const Duration(seconds: 2)),
      );
      reads.last.complete(Amplitude(current: -10, max: -8));
      await tester.pump(const Duration(seconds: 1));
      expect(reads, hasLength(2));
      expect(levels, [-18]);
    },
  );

  test('recorded samples retain short takes and peaks at both ends', () {
    expect(VoiceNoteRecorder.downsample([]), isEmpty);
    expect(VoiceNoteRecorder.downsample([0, 7, 20]), [0, 7, 20]);
    final samples = List.filled(137, 0);
    samples.first = 85;
    samples.last = 93;
    samples[60] = 100;
    final bars = VoiceNoteRecorder.downsample(samples);
    expect(bars.length, VoiceNoteRecorder.waveformBars);
    expect(bars.first, 85);
    expect(bars.last, 93);
    expect(bars.where((peak) => peak == 100), hasLength(1));
  });

  ChatMessage note(
    String id, {
    bool deleted = false,
    List<String> hidden = const [],
    String url = 'https://example.invalid/shared.m4a',
  }) => ChatMessage(
    id: id,
    senderId: 'peer',
    type: MessageType.audio,
    mediaUrl: url,
    deleted: deleted,
    hiddenFor: hidden,
    extras: const {'duration': 4},
  );
  final messages = [
    note('first'),
    note('gone', deleted: true),
    note('private', hidden: ['me']),
    note('uploading', url: ''),
    const ChatMessage(
      id: 'song',
      senderId: 'peer',
      type: MessageType.file,
      mediaUrl: 'https://example.invalid/song.mp3',
      extras: {'fileName': 'song.mp3'},
    ),
    const ChatMessage(id: 'text', senderId: 'me'),
    note('second'),
    note('third'),
  ];

  test('auto-next follows message identity and skips hidden, deleted and non-voice items', () {
    final descending = messages.reversed.toList();
    expect(
      nextVoiceNote(messages, 'first', newestFirst: false, uid: 'me')?.id,
      'second',
    );
    expect(
      nextVoiceNote(descending, 'first', newestFirst: true, uid: 'me')?.id,
      'second',
    );
    expect(
      nextVoiceNote(descending, 'second', newestFirst: true, uid: 'me')?.id,
      'third',
    );
    expect(
      nextVoiceNote(messages, 'first', newestFirst: false, uid: 'other')?.id,
      'private',
    );
    for (final id in ['gone', 'missing', 'song', 'private', 'third']) {
      expect(
        nextVoiceNote(messages, id, newestFirst: false, uid: 'me'),
        isNull,
      );
    }
  });

  test('a call during a pending download invalidates even a late completion after hangup', () async {
    final player = VoiceNotePlayer.instance;
    addTearDown(player.stop);
    final pending = Completer<String?>();
    final resolving = Completer<void>();
    final issues = <VoiceIssue>[];
    final note = VoiceSource(
      owner: Object(),
      id: 'during-call',
      duration: const Duration(seconds: 8),
      valid: () => true,
      onIssue: issues.add,
      resolve: (_) {
        resolving.complete();
        return pending.future;
      },
    );
    final start = player.toggle(note);
    await resolving.future;
    expect(player.loading, isTrue);
    final call = (await AudioSessionManager.instance.acquire(AudioUse.call))!;
    addTearDown(call.release);
    await call.release();
    pending.complete(null);
    await start;
    expect(issues, isEmpty);
    expect(player.loading || player.playing, isFalse);
    expect(AudioSessionManager.instance.activeUse, isNull);
  });

  test(
    'tapping a loading note cancels only its own pending transfer',
    () async {
      final player = VoiceNotePlayer.instance;
      addTearDown(player.stop);
      final pending = Completer<String?>();
      final resolving = Completer<void>();
      final note = VoiceSource(
        owner: Object(),
        id: 'cancelled',
        duration: const Duration(seconds: 3),
        valid: () => true,
        onIssue: (issue) => fail('Cancelled transfer surfaced $issue'),
        resolve: (_) {
          resolving.complete();
          return pending.future;
        },
        cancelDownload: () => pending.complete(null),
      );
      final start = player.toggle(note);
      await resolving.future;
      await player.toggle(note);
      expect(pending.isCompleted, isTrue);
      await start;
      expect(player.loading || player.playing, isFalse);
      expect(AudioSessionManager.instance.activeUse, isNull);
    },
  );

  testWidgets(
    'waveform tap seeks in reading direction, drag commits on release',
    (tester) async {
      currentUserSettings = SettingsModal(darkMode: true, cardScale: 1);
      appTheme = AppColors.dark;
      final seeks = <double>[];
      Widget waveform(TextDirection direction) => MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Directionality(
            textDirection: direction,
            child: SizedBox(
              width: 200,
              child: VoiceWaveform(
                samples: const [0, 45, 100],
                foreground: AppTokens.text,
                duration: const Duration(seconds: 5),
                position: Duration.zero,
                onSeek: seeks.add,
                animate: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(waveform(TextDirection.ltr));
      final slider = find.byType(Slider);
      final start = tester.getTopLeft(slider) + const Offset(50, 24);
      await tester.tapAt(start);
      expect(seeks.single, closeTo(.25, .05));
      seeks.clear();
      await tester.pumpWidget(waveform(TextDirection.rtl));
      await tester.tapAt(start);
      expect(seeks.single, closeTo(.75, .05));
      seeks.clear();
      final drag = await tester.startGesture(start);
      await drag.moveBy(const Offset(100, 0));
      expect(seeks, isEmpty);
      await drag.up();
      expect(seeks.single, closeTo(.25, .05));
    },
  );
}

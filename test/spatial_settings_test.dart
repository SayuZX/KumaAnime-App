import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/audio/spatial/spatial_audio.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/audio/spatial_settings.dart';
import 'package:kumaanime/features/audio/spatial_visualizer.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

final class _Selection extends PlatformFile {
  _Selection(this.uri);
  @override
  final Uri uri;
  @override
  String get name => uri.pathSegments.last;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError(invocation.memberName.toString());
}

class _Picker extends FilePickerPlatform {
  PlatformFile? selection;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => selection;
}

class _Audio extends Fake with ChangeNotifier implements SpatialAudioService {
  int observers = 0;
  int demos = 0;
  final changes = <SpatialParameter, double>{};
  @override
  SpatialAudioPreset preset = SpatialAudioPreset.off;
  @override
  SpatialSettings get settings => preset.settings;
  @override
  SpatialSource source = SpatialSource.none;
  @override
  SpatialAudioStatus status = SpatialAudioStatus.inactive;
  @override
  SpatialAudioCapabilities capabilities = const SpatialAudioCapabilities(
    available: true,
    route: 'bluetooth',
    device: 'Studio Headphones',
  );
  @override
  bool previewing = false;
  @override
  bool busy = false;
  @override
  bool original = false;
  @override
  String? error;

  @override
  void watch() => observers++;
  @override
  void unwatch() => observers--;

  @override
  void select(SpatialAudioPreset value) {
    preset = value;
    notifyListeners();
  }

  @override
  void change(SpatialParameter parameter, double value) {
    changes[parameter] = value;
    notifyListeners();
  }

  @override
  void compareOriginal(bool value) {
    original = value;
    notifyListeners();
  }

  @override
  Future<void> startDemo() async {
    demos++;
    previewing = true;
    source = SpatialSource.demo;
    notifyListeners();
  }

  @override
  Future<void> stopPreview() async {
    previewing = false;
    source = SpatialSource.none;
    notifyListeners();
  }

  @override
  void reset() {
    changes.clear();
    select(SpatialAudioPreset.off);
  }

  void report(SpatialAudioStatus value) {
    status = value;
    notifyListeners();
  }
}

Future<void> _show(
  WidgetTester tester,
  _Audio audio, {
  Size size = const Size(375, 812),
  String language = 'en',
  double scale = 1,
  bool dark = false,
  bool reduced = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(dark ? AppColors.dark : AppColors.light),
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: reduced,
          textScaler: TextScaler.linear(scale),
        ),
        child: child!,
      ),
      home: SpatialAudioPage(service: audio),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _reveal(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    210,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);

  testWidgets(
    'preview starts wet, compares without restarting and releases on exit',
    (tester) async {
      final audio = _Audio();
      await _show(tester, audio);
      expect(audio.observers, 1);
      await captureNova(tester, 'spatial-light');
      await tester.tap(find.text('Play demo'));
      await tester.pumpAndSettle();
      expect(audio.settings.enabled, isTrue);
      expect(audio.previewing, isTrue);
      expect(find.text('Active'), findsNothing);
      expect(find.textContaining('Audio demo'), findsOneWidget);
      await tester.tap(find.text('Original Audio'));
      await tester.pumpAndSettle();
      expect(audio.original, isTrue);
      expect(audio.preset, SpatialAudioPreset.natural);
      await tester.tap(
        find.descendant(
          of: find.byType(Scrollable).first,
          matching: find.text('Spatial Audio'),
        ),
      );
      await tester.pumpAndSettle();
      expect(audio.original, isFalse);
      expect(audio.demos, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(audio.observers, 0);
      expect(audio.previewing, isFalse);
    },
  );

  testWidgets(
    'cancelling or selecting a URL or playlist never changes the preset or starts playback',
    (tester) async {
      final audio = _Audio();
      final previous = FilePickerPlatform.instance;
      final picker = _Picker();
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = previous);
      await _show(tester, audio);
      for (final file in [
        null,
        _Selection(Uri.parse('https://example.invalid/audio.wav')),
        _Selection(Uri.file('/tmp/playlist.m3u8')),
      ]) {
        picker.selection = file;
        await tester.tap(find.text('Choose file'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Choose another local audio file'),
          file == null ? findsNothing : findsOneWidget,
        );
        expect(audio.previewing, isFalse);
        expect(audio.preset, SpatialAudioPreset.off);
      }
    },
  );

  testWidgets(
    'only engine status lights the stage; YouTube and unavailable output stay explicit',
    (tester) async {
      final audio = _Audio()..preset = SpatialAudioPreset.music;
      await _show(tester, audio, dark: true);
      for (final (status, label) in [
        (SpatialAudioStatus.inactive, 'Inactive'),
        (SpatialAudioStatus.initializing, 'Initializing'),
        (SpatialAudioStatus.active, 'Active'),
        (SpatialAudioStatus.unavailable, 'Processing Unavailable'),
        (SpatialAudioStatus.unsupportedSource, 'Unsupported Audio Source'),
        (SpatialAudioStatus.unsupportedDevice, 'Unsupported Device'),
      ]) {
        if (status == SpatialAudioStatus.active) {
          audio.source = SpatialSource.localVideo;
        } else if (status == SpatialAudioStatus.unsupportedSource) {
          audio.source = SpatialSource.youtube;
          audio.capabilities = const SpatialAudioCapabilities(
            available: true,
            route: 'speaker',
          );
        } else if (status == SpatialAudioStatus.unsupportedDevice) {
          audio.capabilities = const SpatialAudioCapabilities();
        }
        audio.report(status);
        await tester.pumpAndSettle();
        expect(find.text(label), findsOneWidget);
        final stage = tester.widget<SpatialAudioVisualizer>(
          find.byType(SpatialAudioVisualizer),
        );
        expect(stage.active, status == SpatialAudioStatus.active);
        if (stage.active) {
          expect(find.textContaining('Studio Headphones'), findsOneWidget);
          expect(tester.binding.hasScheduledFrame, isFalse);
          await captureNova(tester, 'spatial-dark');
        }
        if (status == SpatialAudioStatus.unsupportedSource) {
          expect(
            find.textContaining('Built-in speaker · YouTube'),
            findsOneWidget,
          );
          expect(find.textContaining('official player'), findsOneWidget);
        }
      }
      await tester.tap(find.text('Play demo'));
      await tester.pumpAndSettle();
      expect(audio.demos, 0);
    },
  );

  testWidgets('the active stage stops animating when processing stops', (
    tester,
  ) async {
    final audio = _Audio()..preset = SpatialAudioPreset.studio;
    await _show(tester, audio, reduced: false);
    audio.report(SpatialAudioStatus.active);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.binding.hasScheduledFrame, isTrue);
    audio.report(SpatialAudioStatus.inactive);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets(
    'speaker drag, presets, intensity and custom profile send real parameter changes',
    (tester) async {
      final audio = _Audio()..preset = SpatialAudioPreset.natural;
      await _show(tester, audio);
      await tester.drag(
        find.byType(SpatialAudioVisualizer),
        const Offset(110, 0),
      );
      await tester.pumpAndSettle();
      expect(
        audio.changes[SpatialParameter.angle],
        greaterThan(audio.settings[SpatialParameter.angle]),
      );
      await _reveal(tester, find.text('Concert'));
      await tester.tap(find.text('Concert'));
      await tester.pumpAndSettle();
      expect(audio.preset, SpatialAudioPreset.concert);
      final intensity = find.byKey(const ValueKey(SpatialParameter.intensity));
      await _reveal(tester, intensity);
      await tester.tap(intensity);
      await tester.pumpAndSettle();
      expect(audio.changes[SpatialParameter.intensity], closeTo(.5, .02));
      await _reveal(tester, find.text('Warm'));
      await tester.tap(find.text('Warm'));
      await tester.pumpAndSettle();
      expect(audio.changes[SpatialParameter.profile], 1);
      await _reveal(tester, find.text('Reset spatial audio'));
      await tester.tap(find.text('Reset spatial audio'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(audio.changes, isEmpty);
      expect(audio.preset, SpatialAudioPreset.off);
    },
  );

  for (final (size, scale, dark) in [
    (const Size(320, 568), 2.0, false),
    (const Size(812, 375), 1.2, true),
    (const Size(960, 720), 1.0, false),
  ]) {
    testWidgets('Indonesian layout at $size with ${scale}x text', (
      tester,
    ) async {
      final audio = _Audio()
        ..source = SpatialSource.localAudio
        ..preset = SpatialAudioPreset.studio
        ..previewing = true
        ..status = SpatialAudioStatus.active;
      await _show(
        tester,
        audio,
        language: 'id',
        size: size,
        scale: scale,
        dark: dark,
      );
      expect(find.text('Aktif'), findsOneWidget);
      await captureNova(tester, 'spatial-id-${size.width.toInt()}');
      await _reveal(tester, find.text('Audio Asli'));
      await tester.tap(find.text('Audio Asli'));
      await tester.pumpAndSettle();
      expect(audio.original, isTrue);
      await _reveal(tester, find.text('Atur ulang audio spasial'));
      expect(find.textContaining('pemutar resmi'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

import 'dart:async';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/update/update.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

const _core = ModuleState(
  id: 'core',
  installedVersion: '5.0.261228.01',
  latestVersion: '5.0.261229.02',
  downloadSize: 31457280,
  status: UpdateStatus.available,
  mandatoryReason: 'Your installed version cannot read the new library format.',
  notes:
      'Keep reading while maps download in the background.\n'
      'Visit the resource manager to choose which regions to install.',
);

const _map = ModuleState(
  id: 'world.maps',
  required: true,
  latestVersion: '1.0.261229.01',
  downloadSize: 2097152,
  status: UpdateStatus.available,
);

const _hd = ModuleState(
  id: 'world.hd',
  latestVersion: '1.2.261229.01',
  downloadSize: 10485760,
  status: UpdateStatus.available,
);

const _patch = ModuleState(
  id: 'core',
  installedVersion: '5.0.261229.01',
  latestVersion: '5.0.261230.01',
  status: UpdateStatus.available,
  patchCount: 1,
  apkArchitecture: 'arm64-v8a',
  androidVersionCode: '261229012',
  downloadSize: 3670016,
  fullSize: 85983232,
  notes:
      'Resume an interrupted download from the last verified file.\n'
      'Choose individual regions before entering Nova World.',
);

class _Preview extends Fake implements LocalPatchInfo {
  @override
  String get sourceVersion => _patch.installedVersion!;
  @override
  String get targetVersion => _patch.latestVersion!;
  @override
  String get architecture => 'arm64-v8a';
  @override
  String get notes => 'Local release notes.';
  @override
  int get size => _patch.downloadSize;
}

class _Updates extends Fake with ChangeNotifier implements UpdateController {
  @override
  ModuleState get core => modules.first;
  @override
  List<ModuleState> modules = [_core, _map, _hd];
  @override
  UpdatePreferences preferences = const UpdatePreferences();
  @override
  DateTime? lastChecked = DateTime(2026, 12, 29, 13, 25);
  @override
  String get currentVersion => core.installedVersion!;
  @override
  bool canImportPatch = false;
  @override
  String? externalUpdate;
  @override
  bool hasPreparedApk = false;
  @override
  bool canUseWebsiteInstaller = false;
  @override
  Future<void> openExternalUpdate() async =>
      actions.add('external:${externalUpdate ?? 'website'}');
  @override
  Future<LocalPatchInfo?> pickLocalPatch() async => _Preview();
  @override
  Future<void> installLocalPatch(LocalPatchInfo info) async =>
      actions.add('local:${info.targetVersion}');
  @override
  Future<void> discardLocalPatch() async => actions.add('discard');
  @override
  Future<void> downloadFullApk() async => actions.add('full');
  @override
  Future<void> redownloadPatch() async => actions.add('redownload');
  @override
  bool checking = false;
  @override
  bool worldReady = false;
  @override
  bool internalAllowed = false;
  @override
  String? error;
  @override
  bool mandatory = false;
  @override
  bool shouldNotify = true;
  @override
  UpdateRecord? whatsNew;
  @override
  int storageBytes = 0;
  @override
  int? availableStorage = 4294967296;
  @override
  int get pendingBytes => core.downloadSize;
  @override
  List<UpdateRecord> history = [];

  final actions = <String>[];

  @override
  Future<void> initialize() async {}
  @override
  Future<void> refreshStorage() async {}
  @override
  Future<void> update(String id) async => actions.add('update:$id');
  @override
  Future<void> updateAll() async => actions.add('all');
  @override
  Future<void> installWorld() async =>
      actions.add('world:${preferences.quality}');
  @override
  Future<void> rollback(String id) async => actions.add('rollback:$id');
  @override
  Future<void> remove(String id) async => actions.add('remove:$id');
  @override
  Future<void> check({bool automatic = false}) async =>
      actions.add(automatic ? 'auto' : 'check');
  @override
  Future<void> remindLater() async => actions.add('remind');
  @override
  Future<void> markWhatsNewRead() async => actions.add('read');
  @override
  Future<void> savePreferences(UpdatePreferences value) async {
    preferences = value;
    notifyListeners();
  }

  void progress(UpdateStatus status) {
    modules = [
      _core,
      ModuleState(
        id: _map.id,
        required: true,
        latestVersion: _map.latestVersion,
        downloadSize: _map.downloadSize,
        status: status,
        progress: .25,
        bytesPerSecond: 16384,
        remaining: const Duration(seconds: 96),
      ),
      _hd,
    ];
    notifyListeners();
  }

  @override
  Future<void> pause(String id) async {
    actions.add('pause:$id');
    progress(UpdateStatus.paused);
  }

  @override
  Future<void> resume(String id) async {
    actions.add('resume:$id');
    progress(UpdateStatus.downloading);
  }

  @override
  Future<void> cancel(String id) async {
    actions.add('cancel:$id');
    modules = [_core, _map, _hd];
    notifyListeners();
  }
}

Future<void> _show(
  WidgetTester tester,
  _Updates updates, {
  bool world = false,
  bool prompt = false,
  bool dark = false,
  String locale = 'en',
  double scale = 1,
  Size size = const Size(375, 812),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(updates.dispose);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(dark ? AppColors.dark : AppColors.light),
      locale: Locale(locale),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: TextScaler.linear(scale),
        ),
        child: child!,
      ),
      home: prompt
          ? const Scaffold(body: Text('Home'))
          : UpdateCenterPage(controller: updates, worldOnly: world),
    ),
  );
  await tester.pumpAndSettle();
  if (prompt) {
    unawaited(
      showUpdatePrompts(tester.element(find.text('Home')), controller: updates),
    );
    await tester.pumpAndSettle();
  }
  if (const String.fromEnvironment('NOVA_CAPTURE_DIR').isNotEmpty &&
      find.byType(NovaMark).evaluate().isNotEmpty) {
    final image = tester.widget<Image>(
      find.descendant(
        of: find.byType(NovaMark).first,
        matching: find.byType(Image),
      ),
    );
    await tester.runAsync(
      () => precacheImage(
        image.image,
        tester.element(find.byType(NovaMark).first),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      150,
      scrollable: find.byType(Scrollable).last,
    );
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);
  testWidgets('the release card only quotes the actual download size', (
    tester,
  ) async {
    final updates = _Updates()
      ..canImportPatch = true
      ..modules = [_patch];
    await _show(tester, updates);
    expect(find.text('Stable · arm64-v8a'), findsOneWidget);
    expect(find.text('Android build 261229012'), findsOneWidget);
    expect(find.textContaining('Save '), findsNothing);
    expect(find.textContaining('.patch'), findsNothing);
    expect(find.text('Download size'), findsOneWidget);
    expect(find.text('3.5 MB'), findsOneWidget);
    expect(find.text('Full APK'), findsNothing);
    expect(find.text('Update all'), findsNothing);
    expect(find.text(_patch.notes), findsOneWidget);
    await captureNova(tester, 'update-patch');
    await _tap(tester, 'Update now');
    await _tap(tester, 'Download full APK · 82 MB');
    expect(updates.actions, ['update:core', 'full']);
  });

  for (final (source, label) in [
    ('play', 'Open Google Play'),
    ('website', 'Update on Nova website'),
  ]) {
    testWidgets(
      'a missing compatible APK opens $source instead of downloading',
      (tester) async {
        final updates = _Updates()
          ..externalUpdate = source
          ..modules = const [
            ModuleState(id: 'core', installedVersion: '5.0.261229.01'),
          ];
        await _show(tester, updates);
        expect(find.textContaining('Download patch'), findsNothing);
        expect(find.text('Download full APK'), findsNothing);
        expect(find.text('Install local patch'), findsNothing);
        await _tap(tester, label);
        expect(updates.actions, ['external:$source']);
      },
    );
  }

  testWidgets('a full APK fallback does not promise any patch savings', (
    tester,
  ) async {
    final updates = _Updates()
      ..modules = const [
        ModuleState(
          id: 'core',
          installedVersion: '5.0.261229.01',
          latestVersion: '5.0.261230.01',
          downloadSize: 85983232,
          fullSize: 85983232,
          status: UpdateStatus.available,
        ),
      ];
    await _show(tester, updates);
    expect(find.text('82 MB'), findsOneWidget);
    expect(find.textContaining('Save '), findsNothing);
    expect(find.textContaining('Download patch'), findsNothing);
    expect(find.text('Install local patch'), findsNothing);
    expect(find.textContaining('.patch'), findsNothing);
    expect(find.textContaining('requires the full APK'), findsOneWidget);
    expect(find.text('Update all'), findsNothing);
    await _tap(tester, 'Download full APK');
    expect(updates.actions, ['full']);
  });

  testWidgets(
    'local patch requires consent, including after a back dismissal',
    (tester) async {
      final updates = _Updates()
        ..canImportPatch = true
        ..modules = [_patch];
      await _show(tester, updates, dark: true);
      await _tap(tester, 'Install local patch');
      expect(find.text('Nova · arm64-v8a'), findsOneWidget);
      expect(find.text('Local release notes.'), findsOneWidget);
      expect(find.text('File size'), findsOneWidget);
      expect(find.textContaining('.patch'), findsNothing);
      expect(find.textContaining('Save '), findsNothing);
      expect(updates.actions, isEmpty);
      await captureNova(tester, 'update-local-patch');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(updates.actions, ['discard']);
      await _tap(tester, 'Install local patch');
      await _tap(tester, 'Apply');
      expect(updates.actions, ['discard', 'local:5.0.261230.01']);
    },
  );

  testWidgets('an unavailable patch requires consent for the larger fallback', (
    tester,
  ) async {
    final updates = _Updates()
      ..modules = const [
        ModuleState(
          id: 'core',
          installedVersion: '5.0.261229.01',
          latestVersion: '5.0.261230.01',
          apkArchitecture: 'arm64-v8a',
          androidVersionCode: '261229012',
          downloadSize: 85983232,
          fullSize: 85983232,
          status: UpdateStatus.failed,
          error: 'patch',
        ),
      ];
    await _show(
      tester,
      updates,
      dark: true,
      locale: 'id',
      size: const Size(320, 640),
    );
    expect(find.textContaining('Hemat'), findsNothing);
    expect(find.text('82 MB'), findsOneWidget);
    expect(updates.actions, isEmpty);
    await captureNova(tester, 'update-full-fallback');
    await _tap(tester, 'Unduh APK lengkap');
    expect(updates.actions, ['full']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed chain can be replaced at large Indonesian text sizes', (
    tester,
  ) async {
    final updates = _Updates()
      ..modules = const [
        ModuleState(
          id: 'core',
          installedVersion: '5.0.261229.01',
          latestVersion: '5.0.261230.01',
          patchCount: 2,
          downloadSize: 3670016,
          fullSize: 85983232,
          status: UpdateStatus.failed,
          patchStage: 'verifyingApk',
          error: 'verification',
        ),
      ];
    await _show(
      tester,
      updates,
      size: const Size(320, 568),
      scale: 1.8,
      locale: 'id',
    );
    expect(find.textContaining('Verifikasi gagal.'), findsOneWidget);
    expect(find.text('Memverifikasi aplikasi'), findsNothing);
    expect(find.textContaining('Hemat'), findsNothing);
    expect(find.textContaining('.patch'), findsNothing);
    expect(find.text('3,5 MB'), findsOneWidget);
    await _tap(tester, 'Unduh ulang patch');
    await _tap(tester, 'Unduh APK lengkap · 82 MB');
    expect(updates.actions, ['redownload', 'full']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'installer permission recovery retries the package, not the manifest',
    (tester) async {
      final updates = _Updates()
        ..hasPreparedApk = true
        ..canUseWebsiteInstaller = true
        ..error = 'installPermission'
        ..modules = const [
          ModuleState(
            id: 'core',
            installedVersion: '5.0.261229.01',
            latestVersion: '5.0.261230.01',
            downloadSize: 3670016,
            fullSize: 85983232,
            patchCount: 1,
            status: UpdateStatus.failed,
            error: 'installPermission',
          ),
        ];
      await _show(tester, updates, locale: 'id');
      expect(find.textContaining('Izinkan dari sumber ini'), findsOneWidget);
      expect(find.text('Unduh ulang patch'), findsNothing);
      expect(find.text('Unduh APK lengkap'), findsNothing);
      await captureNova(tester, 'update-installer-permission');
      await _tap(tester, 'Coba lagi');
      await _tap(tester, 'Perbarui di situs Nova');
      expect(updates.actions, ['update:core', 'external:website']);
    },
  );

  testWidgets('a blocked mandatory install does not suggest changing sources', (
    tester,
  ) async {
    final updates = _Updates()
      ..mandatory = true
      ..error = 'installBlocked'
      ..modules = const [
        ModuleState(
          id: 'core',
          installedVersion: '5.0.261229.01',
          latestVersion: '5.0.261230.01',
          status: UpdateStatus.failed,
          error: 'installBlocked',
        ),
      ];
    await _show(
      tester,
      updates,
      dark: true,
      size: const Size(320, 568),
      scale: 1.5,
    );
    expect(find.textContaining('Android blocked installation'), findsOneWidget);
    expect(find.text('Update on Nova website'), findsNothing);
    await _tap(tester, 'Retry');
    expect(updates.actions, ['update:core']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('one action starts the patch from the release prompt', (
    tester,
  ) async {
    final updates = _Updates()..modules = [_patch];
    await _show(tester, updates, prompt: true, locale: 'id');
    expect(find.text('3,5 MB'), findsOneWidget);
    expect(find.textContaining('Hemat'), findsNothing);
    expect(find.textContaining('.patch'), findsNothing);
    await _tap(tester, 'Perbarui sekarang');
    expect(updates.actions, ['auto', 'update:core']);
  });

  testWidgets(
    'install in progress hides the install button and transfer percentage',
    (tester) async {
      final updates = _Updates()
        ..hasPreparedApk = true
        ..modules = const [
          ModuleState(
            id: 'core',
            installedVersion: '5.0.261229.01',
            latestVersion: '5.0.261230.01',
            patchCount: 1,
            downloadSize: 3670016,
            fullSize: 85983232,
            status: UpdateStatus.installing,
          ),
        ];
      await _show(tester, updates, locale: 'id', dark: true);
      expect(find.text('Memasang pembaruan'), findsOneWidget);
      expect(find.text('Pasang'), findsNothing);
      expect(find.text('0%'), findsNothing);
      await captureNova(tester, 'update-installing');
    },
  );

  testWidgets('a running patch reports real transfer speed and time left', (
    tester,
  ) async {
    final updates = _Updates()
      ..modules = const [
        ModuleState(
          id: 'core',
          installedVersion: '5.0.261229.01',
          latestVersion: '5.0.261230.01',
          patchCount: 1,
          downloadSize: 3670016,
          fullSize: 85983232,
          status: UpdateStatus.downloading,
          patchStage: 'downloading',
          progress: .5,
          bytesPerSecond: 131072,
          remaining: Duration(seconds: 14),
        ),
      ];
    await _show(tester, updates, locale: 'id');
    expect(find.text('Mengunduh'), findsOneWidget);
    expect(find.text('3,5 MB'), findsOneWidget);
    expect(find.textContaining('Hemat'), findsNothing);
    expect(find.textContaining('.patch'), findsNothing);
    expect(find.text('50% · 128 KB/s · 00:14 lagi'), findsOneWidget);
    await captureNova(tester, 'update-patch-downloading');
    await _tap(tester, 'Jeda');
    expect(updates.actions, ['pause:core']);
  });

  testWidgets('rebuild hides stale speed and offers cancellation', (
    tester,
  ) async {
    final updates = _Updates()
      ..modules = const [
        ModuleState(
          id: 'core',
          installedVersion: '5.0.261229.01',
          latestVersion: '5.0.261230.01',
          patchCount: 1,
          downloadSize: 3670016,
          fullSize: 85983232,
          status: UpdateStatus.verifying,
          patchStage: 'rebuilding',
          progress: .625,
          bytesPerSecond: 16384,
          remaining: Duration(seconds: 96),
        ),
      ];
    await _show(tester, updates, dark: true);
    expect(find.text('Rebuilding application'), findsOneWidget);
    expect(find.text('62%'), findsOneWidget);
    expect(find.textContaining('KB/s'), findsNothing);
    expect(find.textContaining('01:36'), findsNothing);
    await captureNova(tester, 'update-rebuild');
    await _tap(tester, 'Cancel');
    expect(updates.actions, ['cancel:core']);
  });

  testWidgets('the main page separates updates from uninstalled packs', (
    tester,
  ) async {
    final updates = _Updates();
    await _show(tester, updates);
    await captureNova(tester, 'update-center');
    expect(find.text('Available updates · 1'), findsOneWidget);
    expect(find.textContaining('30 MB'), findsWidgets);
    await _tap(tester, 'Check for updates');
    await _tap(tester, 'Update now');
    expect(find.text('Update all'), findsNothing);
    await _tap(tester, 'Available updates · 1');
    expect(find.text('Nova application'), findsOneWidget);
    expect(find.text('World maps'), findsNothing);
    expect(updates.actions, ['check', 'update:core']);
  });

  testWidgets('update all remains available for a patch and installed packs', (
    tester,
  ) async {
    final updates = _Updates()
      ..modules = const [
        _patch,
        ModuleState(
          id: 'world.maps',
          installedVersion: '1.0.261228.01',
          latestVersion: '1.0.261229.01',
          status: UpdateStatus.available,
        ),
      ];
    await _show(tester, updates, size: const Size(1024, 768));
    await _tap(tester, 'Update all');
    expect(updates.actions, ['all']);
  });

  testWidgets(
    'World estimates reflect graphics and available storage before download',
    (tester) async {
      final updates = _Updates()..availableStorage = 4194304;
      await _show(tester, updates, world: true, dark: true);
      expect(find.text('Download size: 2 MB'), findsOneWidget);
      await _tap(tester, 'Wi-Fi only');
      expect(updates.preferences.wifiOnly, isFalse);
      expect(updates.preferences.mobileData, isTrue);
      await _tap(tester, 'Graphics quality');
      await _tap(tester, 'High');
      expect(find.text('Download size: 12 MB'), findsOneWidget);
      expect(find.textContaining('Free up some storage'), findsOneWidget);
      await _tap(tester, 'Download to play');
      expect(updates.actions, isEmpty);
      await _tap(tester, 'Graphics quality');
      await _tap(tester, 'Standard');
      await _tap(tester, 'Download to play');
      expect(updates.actions, ['world:standard']);
      updates.progress(UpdateStatus.downloading);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('25% · 16 KB/s · 01:36 left'),
        findsNWidgets(2),
      );
      await captureNova(tester, 'update-world');
      await _tap(tester, 'Pause');
      expect(find.text('Paused'), findsOneWidget);
      await _tap(tester, 'Resume');
      await _tap(tester, 'Cancel');
      expect(updates.actions.skip(1), [
        'pause:world.maps',
        'resume:world.maps',
        'cancel:world.maps',
      ]);
      expect(find.text('Download to play'), findsOneWidget);
    },
  );

  testWidgets(
    'large Indonesian text, reduced motion and landscape allow download controls',
    (tester) async {
      final updates = _Updates()..progress(UpdateStatus.downloading);
      await _show(
        tester,
        updates,
        size: const Size(667, 320),
        scale: 2.0,
        locale: 'id',
        world: true,
      );
      await _tap(tester, 'Jeda');
      await captureNova(tester, 'update-landscape');
      await _tap(tester, 'Lanjut');
      await _tap(tester, 'Batal');
      expect(updates.actions.last, 'cancel:world.maps');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'small phone can change channel without exposing internal builds',
    (tester) async {
      final updates = _Updates();
      await _show(tester, updates, size: const Size(320, 640), scale: 1.8);
      await tester.tap(find.byTooltip('Update preferences'));
      await tester.pumpAndSettle();
      await _tap(tester, 'Release channel');
      expect(find.text('Internal development'), findsNothing);
      await _tap(tester, 'Nightly');
      expect(updates.preferences.channel, 'nightly');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'module details show verified files and require confirmation before changes',
    (tester) async {
      final updates = _Updates()
        ..modules = [
          _core,
          const ModuleState(
            id: 'world.maps',
            installedVersion: '1.0.261228.01',
            latestVersion: '1.0.261229.02',
            dependencies: {'world.assets': '1.0.261228.01'},
            checksums: {
              'dawn.bin': '8a0bcffd2de16ec77b539c125c17b86b0dfa7584e54c24ccf3168be4ebee6a14',
            },
            canRollback: true,
            status: UpdateStatus.available,
          ),
        ];
      await _show(tester, updates, world: true);
      final info = find.byTooltip('Module details · World maps');
      await tester.tap(info);
      await tester.pumpAndSettle();
      expect(find.text('World assets 1.0.261228.01+'), findsOneWidget);
      await _tap(tester, 'SHA-256 checksums');
      expect(find.text('dawn.bin'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _tap(tester, 'Remove pack');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(updates.actions, isEmpty);
      await tester.tap(info);
      await tester.pumpAndSettle();
      await _tap(tester, 'Restore previous version');
      await _tap(tester, 'Restore');
      expect(updates.actions, ['rollback:world.maps']);
    },
  );

  testWidgets('an offline check never claims the cached release is current', (
    tester,
  ) async {
    final updates = _Updates()
      ..error = 'offline'
      ..modules = const [
        ModuleState(
          id: 'core',
          installedVersion: '5.0.261228.01',
          latestVersion: '5.0.261228.01',
        ),
      ];
    await _show(tester, updates);
    expect(find.text('Check your internet connection.'), findsOneWidget);
    expect(find.text('Up to date'), findsNothing);
    await _tap(tester, 'Available updates');
    expect(find.text('Up to date'), findsNothing);
    await _tap(tester, 'Check for updates');
    expect(updates.actions, ['check']);
  });

  testWidgets('viewing release notes does not implicitly accept the update', (
    tester,
  ) async {
    final updates = _Updates();
    await _show(tester, updates, prompt: true);
    await _tap(tester, 'Changelog');
    expect(find.text('What’s new'), findsOneWidget);
    expect(find.text(_core.notes), findsOneWidget);
    expect(updates.actions, ['auto']);
  });

  testWidgets('the New Year release is readable through the last section on a small screen', (tester) async {
    final notes = (await rootBundle.loadString('assets/release_notes/stable/5.0.270101.txt')).trim();
    final updates = _Updates()
      ..modules = [
        ModuleState(
          id: 'core',
          installedVersion: '5.0.261230.19',
          latestVersion: '5.0.270101.01',
          status: UpdateStatus.available,
          notes: notes,
        ),
      ];
    await _show(tester, updates, prompt: true, size: const Size(375, 812));
    await _tap(tester, 'Changelog');
    expect(find.textContaining('5.0.270101.01'), findsOneWidget);
    final first = find.text('Nova Together — Premium Experience');
    final second = find.text('Initial Rollout');
    Finder card(Finder title) => find.ancestor(of: title, matching: find.byType(AppCard));
    expect(card(first), findsOneWidget);
    expect(card(second), findsOneWidget);
    final firstCard = tester.widget<AppCard>(card(first));
    final secondCard = tester.widget<AppCard>(card(second));
    final bottom = tester.getBottomLeft(find.byWidget(firstCard.child)).dy;
    final top = tester.getTopLeft(find.byWidget(secondCard.child)).dy;
    expect(top - bottom, greaterThanOrEqualTo(AppSpacing.md));
    expect(find.descendant(of: card(first), matching: second), findsNothing);
    await captureNova(tester, 'nova-new-year-notes');
    final end = find.text('Check for updates');
    await tester.scrollUntilVisible(end, 420, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    expect(find.text('General Improvements'), findsOneWidget);
    expect(find.textContaining('made offline sticker playback'), findsOneWidget);
    expect(end.hitTestable(), findsOneWidget);
    expect(updates.actions, ['auto']);
    await captureNova(tester, 'nova-new-year-notes-end');
  });

  testWidgets('current release separates startup, nameplates and Update Center on a compact phone', (tester) async {
    final notes = await rootBundle.loadString('assets/release_notes/stable/5.0.270101.06.txt');
    final updates = _Updates()..modules = [
      ModuleState(id: 'core', installedVersion: '5.0.270101.06', notes: notes),
    ];
    await _show(tester, updates, dark: true, size: const Size(360, 800));
    await _tap(tester, 'What’s new');
    expect(find.text('Startup and recovery'), findsOneWidget);
    expect(find.text('NChat nameplates'), findsOneWidget);
    expect(find.textContaining('5.0.270101.06'), findsOneWidget);
    await captureNova(tester, 'release-topics');
    final end = find.text('Check for updates');
    await tester.scrollUntilVisible(end, 360, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    expect(find.textContaining('a separate card for each topic'), findsOneWidget);
    await captureNova(tester, 'release-topics-end');
  });

  testWidgets('history keeps CRLF topics separate and preserves unstructured module notes', (tester) async {
    final updates = _Updates()..history = [
      UpdateRecord(
        id: 'core', version: '5.0.270101.06', date: DateTime(2027, 1, 1),
        notes: 'Chat\r\n- Faster replies\r\n\r\n## Reader\r\n- Save progress',
      ),
      UpdateRecord(
        id: 'world.maps', version: '1.0.270101.02', date: DateTime(2027, 1, 1),
        notes: 'A longer coastal path.\nReturn to town from the pier.',
      ),
    ];
    await _show(tester, updates);
    await _tap(tester, 'Update history');
    final chat = find.ancestor(of: find.text('Chat'), matching: find.byType(AppCard));
    final reader = find.ancestor(of: find.text('Reader'), matching: find.byType(AppCard));
    expect(find.descendant(of: chat, matching: find.text('Faster replies')), findsOneWidget);
    expect(find.descendant(of: chat, matching: find.text('Save progress')), findsNothing);
    expect(find.descendant(of: reader, matching: find.text('Save progress')), findsOneWidget);
    expect(find.text('A longer coastal path.\nReturn to town from the pier.'), findsOneWidget);
    expect(updates.actions, isEmpty);
  });

  testWidgets('history shows module-specific status and release notes', (
    tester,
  ) async {
    final updates = _Updates()
      ..history = [
        UpdateRecord(
          id: 'world.regions',
          version: '1.2.261227.01',
          date: DateTime(2026, 12, 27),
          status: UpdateStatus.failed,
          notes: 'Adds the coastal path.',
        ),
      ];
    await _show(tester, updates);
    await _tap(tester, 'Update history');
    expect(find.text('Additional regions'), findsOneWidget);
    expect(find.textContaining('Update failed'), findsOneWidget);
    expect(find.text('Adds the coastal path.'), findsOneWidget);
  });

  testWidgets('optional prompt respects later and never starts a transfer', (
    tester,
  ) async {
    final updates = _Updates();
    await _show(tester, updates, prompt: true);
    await captureNova(tester, 'update-optional');
    expect(find.textContaining('30 MB'), findsOneWidget);
    await _tap(tester, 'Remind me later');
    expect(find.text('Home'), findsOneWidget);
    expect(updates.actions, ['auto', 'remind']);
  });

  testWidgets('a confirmed mandatory update cannot be dismissed by back', (
    tester,
  ) async {
    final updates = _Updates()..mandatory = true;
    await _show(tester, updates, prompt: true, dark: true);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(_core.mandatoryReason!), findsOneWidget);
    expect(find.text('Remind me later'), findsNothing);
    await _tap(tester, 'Update now');
    expect(updates.actions, ['auto', 'update:core']);
  });

  testWidgets(
    'post-install notes take precedence and are acknowledged after reading',
    (tester) async {
      final updates = _Updates()
        ..whatsNew = UpdateRecord(
          id: 'core',
          version: '5.0.261228.01',
          date: DateTime(2026, 12, 28),
          notes: List.filled(
            12,
            'Read offline with your downloaded chapters.',
          ).join('\n'),
        );
      await _show(
        tester,
        updates,
        prompt: true,
        size: const Size(320, 568),
        scale: 1.6,
      );
      expect(find.textContaining('Read offline'), findsOneWidget);
      expect(updates.actions, ['auto']);
      await _tap(tester, 'Continue');
      expect(updates.actions, ['auto', 'read']);
      expect(find.text('Home'), findsOneWidget);
    },
  );
}

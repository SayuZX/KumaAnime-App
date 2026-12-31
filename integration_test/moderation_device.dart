import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart'
    show Finder, LiveWidgetController, find;
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaEventScope;
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/moderation/center.dart';
import 'package:kumaanime/features/nchat/moderation/policy.dart';
import 'package:kumaanime/features/nchat/moderation/repository.dart';
import 'package:kumaanime/features/nchat/notifications/moderation_notice.dart';
import 'package:kumaanime/features/nchat/standing/details.dart';
import 'package:kumaanime/features/nchat/standing/repository.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

// The USB bridge supplies disposable SQLite sessions only. No Firebase login,
// production credentials, real conversations or network push targets are used.
final _driver = LiveWidgetController(WidgetsBinding.instance);
final _l = lookupAppLocalizations(const Locale('id'));
final _view = GlobalKey();
final _surface = ValueNotifier<Widget>(const Scaffold());
final _events = StreamController<void>.broadcast();
late final Socket _bridge;
final _pending = <int, Completer<ModRow>>{};
var _serial = 0;
String? _failure;
String _actor = 'moderator';

Future<ModRow> _request(ModRow body) async {
  final id = ++_serial;
  final completer = _pending[id] = Completer<ModRow>();
  _bridge.writeln(jsonEncode({'id': id, ...body}));
  return completer.future.timeout(const Duration(seconds: 12));
}

void _receive(String line) {
  final frame = jsonDecode(line) as ModRow;
  if (frame.containsKey('changed')) {
    if (frame['changed'] == _actor) _events.add(null);
    return;
  }
  final response = _pending.remove(frame['id'])!;
  if (frame['error'] case final String code) {
    response.completeError(NovaMemberException(code, 'request_rejected'));
  } else {
    response.complete(frame['result'] as ModRow);
  }
}

ModerationRepository _staff(String owner) => ModerationRepository(
  owner: owner,
  current: () => _actor == owner,
  changes: () => _events.stream,
  call: (data) => _request({'session': owner, 'data': data}),
);

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _wait(Finder target) async {
  final timer = Stopwatch()..start();
  while (target.evaluate().isEmpty) {
    if (_failure != null) throw StateError(_failure!);
    if (timer.elapsed > const Duration(seconds: 12)) {
      final visible = find
          .byType(Text)
          .evaluate()
          .map((e) => (e.widget as Text).data)
          .take(16);
      throw StateError('Missing $target: ${visible.join(' / ')}');
    }
    await _driver.pump(const Duration(milliseconds: 60));
  }
  await _driver.pump(const Duration(milliseconds: 320));
}

Future<void> _tap(Finder target) async {
  await _wait(target);
  await Scrollable.ensureVisible(_driver.element(target.first), alignment: .45);
  await _driver.pump(const Duration(milliseconds: 100));
  await _driver.tap(target.first);
  await _driver.pump(const Duration(milliseconds: 350));
}

Future<void> _enter(Finder target, String value) async {
  final field = find.descendant(
    of: target,
    matching: find.byType(EditableText),
  );
  await _wait(field);
  final editing = _driver.state<EditableTextState>(field);
  editing.updateEditingValue(
    TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    ),
  );
  await _driver.pump(const Duration(milliseconds: 350));
}

Future<void> _show(String actor, Widget page) async {
  AppNotification.dismiss();
  _driver
      .state<NavigatorState>(find.byType(Navigator).first)
      .popUntil((r) => r.isFirst);
  _surface.value = const Scaffold();
  await _driver.pump(const Duration(milliseconds: 500));
  _actor = actor;
  _surface.value = page;
  await _driver.pump(const Duration(milliseconds: 350));
}

Future<void> _capture(String stage) async {
  if (_failure != null) throw StateError(_failure!);
  await WidgetsBinding.instance.endOfFrame;
  final view =
      _view.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await view.toImage(pixelRatio: 1.4);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await _request({
      'stage': stage,
      'pixels': base64Encode(bytes!.buffer.asUint8List()),
    });
  } finally {
    image.dispose();
  }
}

Future<void> _run() async {
  await _wait(find.byType(Navigator));
  await _show('member', ModeratorCenter(repository: _staff('member')));
  await _wait(find.text(_l.reqDenied));
  await _capture('denied');
  await _show('moderator', ModeratorCenter(repository: _staff('moderator')));
  await _wait(_key('queue.users'));
  await _capture('center');
  await _tap(_key('queue.users'));
  await _enter(_key('moderator.search'), 'selene');
  await _tap(_key('member.member'));
  await _tap(_key('dossier.violation'));
  await _enter(_key('standing.reason'), 'Spam berulang');
  await _tap(_key('moderation.images'));
  await _enter(_key('moderation.evidence'), 'Promosi berulang di grup');
  await _tap(_key('moderation.review'));
  await _wait(_key('moderation.confirm'));
  await _capture('confirmation');
  await _tap(_key('moderation.confirm'));
  await _wait(find.text(_l.modLabel('images')));
  AppNotification.dismiss();
  await _driver.pump(const Duration(milliseconds: 350));
  await _capture('dossier');
  final notice = await _request({'stage': 'enforced'});
  final payload = (notice['payload'] as Map).cast<String, String>();
  final repository = StandingRepository(
    owner: 'member',
    current: () => _actor == 'member',
    changes: () => _events.stream,
    call: (data) => _request({'session': 'member', 'data': data}),
  );
  await _show(
    'member',
    Scaffold(
      body: SafeArea(
        child: ListView(
          children: [
            ModerationNotice(
              repository: repository,
              payload: payload,
              createdAt: DateTime.fromMillisecondsSinceEpoch(notice['time']),
              onRead: null,
            ),
          ],
        ),
      ),
    ),
  );
  await _wait(find.text('Nova Moderation'));
  await _capture('notice');
  await _show(
    'member',
    StandingDetails(
      repository: repository,
      id: payload['violationId']!,
      appealFirst: true,
    ),
  );
  await _enter(_key('standing.reason'), 'Mohon periksa lagi');
  await _tap(_key('standing.appeal'));
  await _wait(find.text(_l.ncStandingSubmitted));
  await _request({'stage': 'appeal'});
  await _wait(find.textContaining(_l.ncStandingApproved));
  await _capture('restored');
  await _request({'stage': 'done'});
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kDebugMode ||
      !Platform.isAndroid ||
      novaApiBaseUrl != 'https://nova.invalid' ||
      (await PackageInfo.fromPlatform()).packageName !=
          'app.kumaanime.moderationqa') {
    throw StateError('Use the isolated moderation QA package');
  }
  currentUserSettings = SettingsModal(
    darkMode: true,
    locale: 'id',
    cardScale: 1,
    hapticFeedback: false,
  );
  appTheme = AppColors.dark;
  userPreferences = UserPreferencesModal.defaults();
  FlutterError.onError = (details) {
    _failure ??=
        '${details.exceptionAsString().split('\n').first} ${details.stack?.toString().split('\n').take(3).join(' ')}';
  };
  _bridge = await Socket.connect(
    InternetAddress.loopbackIPv4,
    38841,
    timeout: const Duration(seconds: 8),
  );
  _bridge
      .cast<List<int>>()
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen(_receive);
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(appTheme),
      locale: const Locale('id'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (_, child) => RepaintBoundary(
        key: _view,
        child: NovaEventScope(child: AppNotificationHost(child: child!)),
      ),
      home: ValueListenableBuilder<Widget>(
        valueListenable: _surface,
        builder: (_, page, child) => page,
      ),
    ),
  );
  try {
    await WidgetsBinding.instance.waitUntilFirstFrameRasterized.timeout(
      const Duration(seconds: 12),
    );
    await _run();
  } catch (error, stack) {
    _bridge.writeln(
      jsonEncode({
        'failure': '$error',
        'at': stack.toString().split('\n').take(6).toList(),
      }),
    );
    await _bridge.flush();
  } finally {
    await _bridge.close();
  }
}

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

import '../models/app_icon_model.dart';
import '../services/app_icon_service.dart';
import '../services/icon_entitlement_service.dart';

class AppIconController extends ChangeNotifier with WidgetsBindingObserver {
  AppIconController({AppIconService? service})
    : _service = service ?? AppIconService();

  static final instance = AppIconController();
  final AppIconService _service;
  StreamSubscription<String?>? _accounts;
  StreamSubscription<String>? _billing;
  Timer? _timer;
  String? _uid;
  int _revision = 0;
  int _pages = 0;
  bool _foreground = true;
  bool _syncing = false;
  bool _pending = false;
  bool _disposed = false;
  bool _applying = false;
  bool _loading = true;
  String? _error;
  String _selected = AppIconModel.defaultId;
  IconAccess _access = const IconAccess();

  List<AppIconModel> get icons => _service.icons;
  String get currentId => _selected;
  bool get active => _access.active;
  bool get loading => _loading;
  bool get applying => _applying;
  String? get errorCode => _error;
  AppLocalizations get _strings =>
      lookupAppLocalizations(Locale(currentUserSettings?.locale ?? 'en'));

  void start() {
    if (_accounts != null) return;
    WidgetsBinding.instance.addObserver(this);
    final entitlements = _service.entitlements;
    _uid = entitlements.uid;
    _revision++;
    _accounts = entitlements.accounts.listen((uid) {
      if (_uid != uid) _accountChanged(uid);
    });
    _billing = entitlements.changes.listen((uid) {
      if (uid == _uid) unawaited(refresh());
    });
    unawaited(refresh());
  }

  void open() {
    _pages++;
    if (_accounts == null) {
      start();
    } else if (!_syncing) {
      unawaited(refresh());
    }
  }

  void close() {
    _pages--;
    _schedule();
  }

  void _accountChanged(String? uid) {
    _uid = uid;
    _revision++;
    _timer?.cancel();
    _access = const IconAccess();
    _loading = true;
    if (hasListeners) notifyListeners();
    // Don't queue logout behind a slow token request for the previous account.
    unawaited(_reconcile(uid, _revision));
  }

  Future<void> _reconcile(String? uid, int revision) async {
    try {
      await _service.launcher.reconcileLocal(uid);
    } on PlatformException catch (error) {
      if (revision == _revision) _fail(error.code);
    } on MissingPluginException {
      if (revision == _revision) _fail('missing_plugin');
      return;
    }
    if (revision == _revision) await refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      unawaited(refresh());
    } else {
      _timer?.cancel();
    }
  }

  void _schedule() {
    _timer?.cancel();
    if (_disposed ||
        !_foreground ||
        _uid == null ||
        (_pages == 0 && _selected == AppIconModel.defaultId))
      return;
    const interval = Duration(minutes: 1);
    final remaining = _access.expiresAt?.difference(DateTime.now());
    final due = _access.active && remaining != null && remaining <= interval;
    _timer = Timer(due ? remaining : interval, () {
      if (due) {
        _access = const IconAccess();
        notifyListeners();
      }
      unawaited(refresh());
    });
  }

  void _fail(String code) {
    if (_disposed) return;
    _loading = false;
    _access = const IconAccess();
    _error = switch (code) {
      'missing_plugin' || 'unsupported' || 'entitlement_unavailable' => code,
      _ => 'load_failed',
    };
    notifyListeners();
  }

  Future<void> refresh() async {
    if (_disposed) return;
    if (_syncing || _applying) {
      _pending = true;
      return;
    }
    _syncing = true;
    final revision = _revision;
    try {
      final result = await _service.refresh();
      if (revision != _revision || _disposed) return;
      final error = result.access.unavailable
          ? 'entitlement_unavailable'
          : null;
      final changed =
          _loading ||
          _selected != result.selected ||
          active != result.access.active ||
          error != _error;
      _loading = false;
      _selected = result.selected;
      _access = result.access;
      _error = error;
      if (changed) notifyListeners();
      if (result.access.restored && _selected == AppIconModel.defaultId) {
        final l = _strings;
        AppNotification.info('${l.appIconExpired}\n${l.appIconRestored}');
      }
    } on MissingPluginException {
      if (revision == _revision) _fail('missing_plugin');
    } on PlatformException catch (error) {
      if (revision == _revision) _fail(error.code);
    } on FormatException {
      if (revision == _revision) _fail('load_failed');
    } on FlutterError {
      if (revision == _revision) _fail('load_failed');
    } finally {
      _syncing = false;
      _finish();
    }
  }

  void _finish() {
    if (_syncing || _applying) return;
    if (_pending) {
      _pending = false;
      unawaited(refresh());
    } else {
      _schedule();
    }
  }

  Future<void> apply(String id) async {
    if (_applying || _disposed || id == _selected) return;
    final revision = ++_revision;
    if (_syncing) _pending = true;
    _timer?.cancel();
    _applying = true;
    notifyListeners();
    try {
      await _service.apply(id, _uid, _access);
      if (_disposed || revision != _revision) return;
      _selected = id;
      final l = _strings;
      AppNotification.success('${l.appIconChanged}\n${l.appIconChangedBody}');
    } on PlatformException catch (error) {
      if (_disposed || revision != _revision) return;
      final l = _strings;
      AppNotification.error(switch (error.code) {
        'subscription_required' => l.appIconSubscriberOnly,
        'entitlement_unavailable' => l.appIconVerifyFailed,
        'unsupported' => l.appIconUnsupported,
        _ => l.appIconApplyFailed,
      });
      _pending = true;
    } on MissingPluginException {
      if (revision == _revision) _fail('missing_plugin');
    } finally {
      _applying = false;
      if (!_disposed) {
        notifyListeners();
        _finish();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    _timer?.cancel();
    _accounts?.cancel();
    _billing?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

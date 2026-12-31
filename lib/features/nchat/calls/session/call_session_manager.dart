import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/features/nchat/settings/security/protection.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';

final class CallSessionManager extends ChangeNotifier {
  static final instance = CallSessionManager();

  final _closedDirect = <String>{};
  static final _random = Random.secure();

  bool canReceive(String id) =>
      !_closedDirect.contains(id) && _current?.id != id;

  void dismissIncoming(String id) {
    if (_closedDirect.add(id) && _closedDirect.length > 128) {
      _closedDirect.remove(_closedDirect.first);
    }
  }

  CallSessionLease? forNativeAction(Object? nativeId) {
    final active = _current;
    return active != null && active.nativeId == nativeId ? active : null;
  }

  CallSessionLease? _current;
  CallSessionLease? get current => _current;
  bool get busy => _current != null;
  CallPhase get phase => _current?.phase ?? CallPhase.idle;

  CallSessionLease? reserveGroup({
    required String id,
    required String title,
    required bool video,
    required WidgetBuilder restore,
    required Future<void> Function() leave,
  }) => _reserve(id, title, video, leave, groupPage: restore);

  CallSessionLease? reserveDirect({
    required String id,
    required String title,
    required bool video,
    required VoidCallback restore,
    required Future<void> Function() leave,
    bool preparing = false,
  }) => canReceive(id)
      ? _reserve(
          id,
          title,
          video,
          leave,
          directPage: restore,
          preparing: preparing,
        )
      : null;

  CallSessionLease? _reserve(
    String id,
    String title,
    bool video,
    Future<void> Function() leave, {
    WidgetBuilder? groupPage,
    VoidCallback? directPage,
    bool preparing = false,
  }) {
    if (busy) return null;
    final lease = CallSessionLease._(
      this,
      id,
      title,
      video,
      leave,
      groupPage,
      directPage,
      '${_random.nextInt(1 << 32)}:${_random.nextInt(1 << 32)}',
      preparing,
    );
    _current = lease;
    notifyListeners();
    return lease;
  }

  void _changed() => notifyListeners();
}

final class CallSessionLease {
  CallSessionLease._(
    this._owner,
    this.id,
    this.title,
    this.video,
    this._leave,
    this._groupPage,
    this._directPage,
    this.nativeId,
    bool preparing,
  ) : _phase = preparing
          ? CallPhase.preparing
          : _groupPage == null
          ? CallPhase.ringing
          : CallPhase.connecting;

  final CallSessionManager _owner;
  final String id;
  final String nativeId;
  final String title;
  final bool video;
  final Future<void> Function() _leave;
  final WidgetBuilder? _groupPage;
  final VoidCallback? _directPage;
  final Stopwatch _watch = Stopwatch();
  DateTime? _connectedAt;
  bool _delivered = false;
  CallPhase _phase;
  bool _minimized = false;
  Future<void>? _leaving;

  CallPhase get phase => _phase;
  bool get group => _groupPage != null;
  bool get minimized => _minimized;
  bool get current => identical(_owner.current, this);
  Duration get elapsed => _watch.elapsed;
  DateTime? get connectedAt => _connectedAt;
  bool get delivered => _delivered;

  void acknowledgeRing() {
    if (!current || _delivered || phase != CallPhase.ringing) return;
    _delivered = true;
    _owner._changed();
  }

  static const _transitions = {
    CallPhase.preparing: {CallPhase.ringing, CallPhase.ending},
    CallPhase.ringing: {CallPhase.connecting, CallPhase.ending},
    CallPhase.connecting: {
      CallPhase.ongoing,
      CallPhase.reconnecting,
      CallPhase.ending,
    },
    CallPhase.ongoing: {CallPhase.reconnecting, CallPhase.ending},
    CallPhase.reconnecting: {CallPhase.ongoing, CallPhase.ending},
    CallPhase.ending: {CallPhase.ended},
  };

  void _move(CallPhase next) {
    if (!current || !(_transitions[_phase]?.contains(next) ?? false)) return;
    _phase = next;
    if (next == CallPhase.ongoing) {
      _connectedAt ??= DateTime.now();
      _watch.start();
    }
    if (next == CallPhase.ending) _watch.stop();
    _owner._changed();
  }

  void ringing() => _move(CallPhase.ringing);
  void connecting() => _move(CallPhase.connecting);
  void connected() => _move(CallPhase.ongoing);
  void reconnecting() => _move(CallPhase.reconnecting);
  void ending() => _move(CallPhase.ending);

  void minimize() {
    if (!current || _minimized || phase == CallPhase.ending) return;
    _minimized = true;
    _owner._changed();
  }

  void restorePageShown() {
    if (!current || !_minimized) return;
    _minimized = false;
    _owner._changed();
  }

  Widget Function(({String contentId, String unitId}) seed)? watchPage;

  void restore(
    NavigatorState navigator, {
    ({String contentId, String unitId})? watchSeed,
  }) {
    if (!current || !_minimized || phase == CallPhase.ending) return;
    restorePageShown();
    final builder = _groupPage;
    if (builder == null) {
      _directPage!();
    } else {
      unawaited(
        NChatRoutes.push<void>(
          navigator.overlay!.context,
          NChatLockGate(
            child: watchSeed == null
                ? Builder(builder: builder)
                : watchPage?.call(watchSeed) ?? Builder(builder: builder),
          ),
          fullscreenDialog: true,
        ),
      );
    }
  }

  Future<void> leave() {
    if (!current) return Future.value();
    return _leaving ??= Future.sync(_leave);
  }

  void release() {
    if (!current) return;
    ending();
    _phase = CallPhase.ended;
    _minimized = false;
    if (!group) _owner.dismissIncoming(id);
    _owner._current = null;
    _owner._changed();
  }
}

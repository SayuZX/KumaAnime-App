import 'dart:async';

import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../content.dart';
import '../playback/playback.dart';
import 'cards.dart';

class NovaContentPartyPage extends StatefulWidget {
  const NovaContentPartyPage({
    super.key,
    required this.refId,
    this.hostItem,
    this.hostUnit,
  });
  final String refId;
  final ContentItem? hostItem;
  final ContentUnit? hostUnit;
  @override
  State<NovaContentPartyPage> createState() => _PartyState();
}

class _PartyState extends State<NovaContentPartyPage> {
  final _repo = ContentRepository.instance;
  final _owner = ChatService.instance.uid;
  final _sync = ValueNotifier<PartyClock>((
    playing: false,
    position: Duration.zero,
  ));
  final _cancel = Completer<void>();
  final _elapsed = Stopwatch()..start();
  bool _host = false, _ended = false, _failed = false, _busy = false;
  ContentItem? _item;
  ContentUnit? _unit;
  Timer? _timer;
  PartyClock? _pending;
  Duration _lastWrite = Duration.zero;
  Duration _captured = Duration.zero;
  int _missed = 0;
  @override
  void initState() {
    super.initState();
    unawaited(_join());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _cancel.complete();
    _sync.dispose();
    if (_host && !_ended) unawaited(_finish());
    super.dispose();
  }

  Future<ContentData> _command(String action, [ContentData data = const {}]) {
    if (_owner == null || ChatService.instance.uid != _owner)
      throw const ContentFailure('unauthenticated');
    return _repo.command(action, {
      'partyId': widget.refId,
      'account': _owner,
      ...data,
    });
  }

  Future<void> _finish() async {
    try {
      await _command('partyUpdate', {'ended': true});
    } on ContentFailure {
      /* Server lease expires if the host disconnects. */
    }
  }

  void _stop() {
    _timer?.cancel();
    if (mounted) setState(() => _ended = true);
  }

  Future<ContentData?> _read() async {
    final start = _elapsed.elapsed;
    final state = await _command('partyState');
    if (!mounted) return null;
    if (state['ended'] == true) {
      _stop();
      return null;
    }
    final playing = state['playing'] == true;
    final lag = playing ? (_elapsed.elapsed - start) ~/ 2 : Duration.zero;
    _sync.value = (
      playing: playing,
      position: Duration(milliseconds: state['position'] as int) + lag,
    );
    return state;
  }

  Future<void> _join() async {
    try {
      final state = await _read();
      if (state == null || !mounted) return;
      _host = state['host'] == true;
      final id = state['contentId'] as String;
      final unitId = state['unitId'] as String;
      final item =
          widget.hostItem ??
          await _repo.detail(id, abortTrigger: _cancel.future);
      if (!mounted) return;
      if (item.readable || item.id != id)
        throw const ContentFailure('invalid_content');
      final unit =
          widget.hostUnit ??
          await _repo.resolve(id, unitId, abortTrigger: _cancel.future);
      if (!mounted) return;
      if (unit.id != unitId || (!_host && unit.sources.isEmpty))
        throw const ContentFailure('unavailable');
      if (!_host && await _read() == null) return;
      if (!mounted) return;
      setState(() {
        _item = item;
        _unit = unit;
      });
      if (!_host)
        _timer = Timer.periodic(const Duration(seconds: 2), (_) => _exchange());
    } on ContentFailure {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _broadcast(bool playing, Duration position) {
    if (_ended || !mounted) return;
    _captured = _elapsed.elapsed;
    _pending = (playing: playing, position: position);
    _schedule();
  }

  void _schedule() {
    if (_busy || _timer?.isActive == true) return;
    final delay =
        const Duration(milliseconds: 1200) - (_elapsed.elapsed - _lastWrite);
    _timer = Timer(delay.isNegative ? Duration.zero : delay, _exchange);
  }

  Future<void> _exchange() async {
    if (_busy || _ended || !mounted) return;
    _busy = true;
    try {
      if (_host) {
        final clock = _pending;
        if (clock == null) return;
        _pending = null;
        _lastWrite = _elapsed.elapsed;
        final state = await _command('partyUpdate', {
          'playing': clock.playing,
          'position':
              (clock.position +
                      (clock.playing ? _lastWrite - _captured : Duration.zero))
                  .inMilliseconds,
        });
        if (state['ended'] == true) _stop();
      } else {
        await _read();
      }
      _missed = 0;
    } on ContentFailure catch (e) {
      if (++_missed >= 3 ||
          e.code == 'permission-denied' ||
          e.code == 'unauthenticated')
        _stop();
    } finally {
      _busy = false;
      if (_host && mounted && !_ended && _pending != null) _schedule();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (!_ended && _item != null)
      return NovaPlaybackPage(
        item: _item!,
        unit: _unit!,
        units: [_unit!],
        partySync: _host ? null : _sync,
        onPartyState: _host ? _broadcast : null,
      );
    return Scaffold(
      appBar: AppBar(title: Text(l.cbParty)),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: AppSpacing.cardInsets,
            child: _failed || _ended
                ? NovaContentError(
                    message: _ended ? l.cbEnded : l.cbPartyError,
                    onRetry: _ended
                        ? null
                        : () {
                            setState(() => _failed = false);
                            unawaited(_join());
                          },
                  )
                : const CircularProgressIndicator(),
          ),
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:io';

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:file_picker/file_picker.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/models/playerControllers/betterPlayer.dart';
import 'package:kumaanime/ui/models/playerControllers/fvp.dart';
import 'package:kumaanime/ui/models/playerControllers/videoController.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/ui/pages/watch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'listening.dart';

Future<void> openBoardParty(
  BuildContext context, {
  required NovaDocument post,
  required String uid,
  required DateTime startsAt,
  required DateTime endsAt,
  required String title,
  required bool audio,
}) async {
  final loc = AppLocalizations.of(context);
  final confirmed = await AppDialog.confirm(
    context,
    title: title,
    body: context.spaceText(
      'Select your own local copy. Only the clock is shared. Playback starts at the group position and catches up after a pause.',
      'Pilih salinan lokalmu. Hanya waktu yang dibagikan. Pemutaran mengikuti posisi bersama dan menyesuaikan kembali setelah jeda.',
    ),
    confirmLabel: context.spaceText('Choose file', 'Pilih berkas'),
    cancelLabel: loc.ncCancel,
  );
  if (!confirmed || !context.mounted) return;
  String? path;
  try {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: audio
          ? ['mp3', 'wav', 'flac', 'm4a', 'aac', 'ogg', 'opus']
          : ['mkv', 'mp4', 'webm', 'mov', 'avi', 'm4v'],
    );
    if (!context.mounted || files.isEmpty) return;
    path = files.first.path;
    if (path == null || !await File(path).exists()) {
      if (context.mounted) AppNotification.error(loc.watchPlaybackFailed);
      return;
    }
  } on Exception {
    if (context.mounted) AppNotification.error(loc.watchPlaybackFailed);
    return;
  }
  if (!context.mounted || uid != SocialService.instance.memberUid) return;
  await NChatRoutes.push<void>(
    context,
    _Party(post: post, uid: uid, startsAt: startsAt, endsAt: endsAt, title: title, path: path, audio: audio),
  );
}

// Watch invokes play after loading, on resume, and when the user unpauses.
// Seek first so a late join never briefly plays the beginning of the file.
mixin _JoinOnPlay on VideoController {
  late Duration Function() livePosition;

  @override
  Future<void> play() async {
    if (isInitialized != true) return;
    final target = livePosition();
    if (target.isNegative || (duration != null && duration! > 0 && target.inMilliseconds >= duration!))
      return;
    if (((position ?? 0) - target.inMilliseconds).abs() > 350) await seekTo(target);
    if (isInitialized == true) await super.play();
  }
}

class _AndroidPartyPlayer extends BetterPlayerWrapper with _JoinOnPlay {}

class _DesktopPartyPlayer extends FvpWrapper with _JoinOnPlay {}

class _Party extends StatefulWidget {
  const _Party({
    required this.post,
    required this.uid,
    required this.startsAt,
    required this.endsAt,
    required this.title,
    required this.path,
    required this.audio,
  });
  final NovaDocument post;
  final String uid, title, path;
  final DateTime startsAt, endsAt;
  final bool audio;

  @override
  State<_Party> createState() => _PartyState();
}

class _PartyState extends State<_Party> with WidgetsBindingObserver {
  late final StreamSubscription<NovaSnapshot> _subscription;
  final _elapsed = Stopwatch();
  final _audioClock = ValueNotifier(Duration.zero);
  bool _listening = false;
  Timer? _timer;
  VideoController? _player;
  Duration? _atSync;
  bool _ended = false;
  bool _syncing = false;
  bool _failed = false;
  bool _seeking = false;
  bool _foreground = true;

  Duration get _position => _atSync! + _elapsed.elapsed;
  Duration get _length => widget.endsAt.difference(widget.startsAt);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscription = widget.post.snapshots().listen((doc) {
      if (!doc.exists && !doc.fromCache) _finish();
    }, onError: (Object error) => _finish());
    unawaited(_sync());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      if (_atSync != null && _position >= _length) {
        _finish();
      } else if (_atSync == null || _elapsed.elapsed > const Duration(minutes: 1)) {
        unawaited(_sync());
      } else {
        _tick();
      }
    } else {
      _timer?.cancel();
    }
  }

  Future<void> _sync() async {
    if (_syncing || _ended) return;
    _syncing = true;
    final roundTrip = Stopwatch()..start();
    try {
      final clock = await SocialService.instance.callAsMember(widget.uid, 'nchatBoard', {
        'action': 'sync',
        'id': widget.post.parent.parent!.id,
        'postId': widget.post.id,
      });
      if (!mounted || _ended) return;
      final server = DateTime.fromMillisecondsSinceEpoch(clock['now'] as int);
      _atSync = server.difference(widget.startsAt) + roundTrip.elapsed ~/ 2;
      _elapsed
        ..reset()
        ..start();
      _failed = false;
      _tick();
    } on Exception catch (error) {
      if (!mounted || _ended) return;
      AppNotification.error(spaceFailure(context, error));
      _timer?.cancel();
      setState(() {
        _player = null;
        _listening = false;
        _failed = true;
      });
    } finally {
      _syncing = false;
    }
  }

  void _finish() {
    if (!mounted || _ended) return;
    _timer?.cancel();
    setState(() {
      _player = null;
      _listening = false;
      _ended = true;
    });
  }

  void _tick() {
    _timer?.cancel();
    if (!mounted || !_foreground || _ended || _failed || _atSync == null) return;
    final target = _position;
    if (target >= _length || widget.uid != SocialService.instance.memberUid) {
      _finish();
      return;
    }
    if (target.isNegative) {
      setState(() {});
      _timer = Timer(Duration(milliseconds: (-target.inMilliseconds).clamp(1, 1000).toInt()), _tick);
      return;
    }
    if (widget.audio) {
      _audioClock.value = target;
      if (_ended) return;
      if (!_listening) setState(() => _listening = true);
    } else if (_player == null) {
      final _JoinOnPlay player = Platform.isAndroid ? _AndroidPartyPlayer() : _DesktopPartyPlayer();
      player.livePosition = () => _position;
      setState(() => _player = player);
    } else {
      final player = _player!;
      final duration = player.duration;
      if (duration != null && duration > 0 && target.inMilliseconds >= duration) {
        _finish();
        return;
      }
      if (!_seeking &&
          player.isInitialized == true &&
          player.isPlaying == true &&
          player.isBuffering != true &&
          ((player.position ?? 0) - target.inMilliseconds).abs() > 1250) {
        unawaited(_catchUp(player, target));
      }
    }
    _timer = Timer(Duration(milliseconds: (_length - target).inMilliseconds.clamp(1, 1000).toInt()), _tick);
  }

  Future<void> _catchUp(VideoController player, Duration target) async {
    _seeking = true;
    try {
      await player.seekTo(target);
    } on Exception {
      if (mounted && _player == player) {
        _timer?.cancel();
        setState(() {
          _player = null;
          _failed = true;
        });
      }
    } finally {
      _seeking = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _subscription.cancel();
    _audioClock.dispose();
    WidgetsBinding.instance.removeObserver(this);
    // Watch owns and disposes its controller, including focus and wakelock.
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    if (player != null) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => PlayerDataProvider(
              initialStreams: const [],
              initialStream: VideoStream(
                quality: 'default',
                url: widget.path,
                server: 'local',
                backup: false,
              ),
              epLinks: const [],
              showTitle: widget.title,
              showId: 0,
              selectedSource: 'default',
              startIndex: 0,
              altDatabases: const [],
              lastWatchDuration: null,
            ),
          ),
          ChangeNotifierProvider(create: (_) => PlayerProvider(player, true)),
        ],
        child: Watch(controller: player, localSource: true),
      );
    }
    return Scaffold(
      body: Column(
        children: [
          NChatFloatingHeader(
            title: widget.title,
            showAvatar: false,
            subtitle: widget.audio
                ? context.spaceText('Listening party', 'Dengar bareng')
                : context.spaceText('Watch party', 'Nonton bareng'),
          ),
          Expanded(
            child: SpaceBody(
              child: Center(
                child: SingleChildScrollView(
                  child: Padding(
                    padding: AppSpacing.cardInsets,
                    child: _ended
                        ? Text(context.spaceText('This session has ended.', 'Sesi sudah berakhir.'))
                        : _failed
                        ? AppButton.secondary(
                            icon: AppIcons.refresh,
                            label: AppLocalizations.of(context).retry,
                            onPressed: () {
                              setState(() => _failed = false);
                              unawaited(_sync());
                            },
                          )
                        : _listening
                        ? PartyListening(path: widget.path, clock: _audioClock, onEnd: _finish)
                        : _atSync == null
                        ? const AppLoading(size: 24)
                        : PartyCountdown(remaining: -_position),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PartyCountdown extends StatelessWidget {
  const PartyCountdown({super.key, required this.remaining});
  final Duration remaining;

  @override
  Widget build(BuildContext context) {
    final text = context.appColors.typography;
    final seconds = remaining.isNegative
        ? 0
        : (remaining.inMicroseconds / Duration.microsecondsPerSecond).ceil();
    String digits(int n) => n.toString().padLeft(2, '0');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          context.spaceText('Playback starts in', 'Pemutaran dimulai dalam'),
          style: text.bodySub,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          '${digits(seconds ~/ 3600)}:${digits(seconds ~/ 60 % 60)}:${digits(seconds % 60)}',
          style: text.title,
        ),
      ],
    );
  }
}

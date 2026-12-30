import 'dart:async';
import 'dart:convert';

import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/music/playback.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/trackWidgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

/// A transport is eligible for playback only while its view is on screen.
class MusicYouTubeView extends StatefulWidget {
  const MusicYouTubeView({
    required super.key,
    required this.music,
    required this.track,
    required this.request,
  });

  final MusicController music;
  final MusicTrack track;
  final int request;

  @override
  State<MusicYouTubeView> createState() => _MusicYouTubeViewState();
}

class _MusicYouTubeViewState extends State<MusicYouTubeView> {
  YouTubeTransport? _transport;
  WebViewController? _view;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final music = widget.music;
      final request = widget.request;
      if (request != music.videoRequest || !music.videoCanAttach) return;
      final route = ModalRoute.of(context);
      bool visible() =>
          mounted &&
          route?.isCurrent != false &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      if (!visible() || context.size!.shortestSide < 200) {
        music.hideVideo(request);
        return;
      }
      if (WebViewPlatform.instance is! AndroidWebViewPlatform &&
          WebViewPlatform.instance is! WebKitWebViewPlatform) {
        music.videoPresented();
        music.videoUnavailable(request, external: true);
        return;
      }
      final transport = YouTubeTransport._(
        music,
        widget.track,
        request,
        visible,
      );
      if (!music.attachVideo(request, transport)) return;
      _transport = transport;
      unawaited(
        transport._initialize((web) {
          if (mounted) setState(() => _view = web);
        }),
      );
    });
  }

  @override
  void dispose() {
    final music = widget.music;
    final request = widget.request;
    final transport = _transport;
    if (transport != null) {
      scheduleMicrotask(() => music.hideVideo(request, player: transport));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final web = _view;
    return web == null
        ? const Center(child: AppLoading())
        : WebViewWidget(controller: web);
  }
}

class YouTubeTransport implements YouTubePlayback, MusicRatePlayback {
  YouTubeTransport._(this.music, this.track, this.request, this._visible);

  final bool Function() _visible;
  final MusicController music;
  final MusicTrack track;
  final int request;
  WebViewController? _controller;
  bool _closed = false;
  bool _ready = false;

  bool _canRun() {
    if (_closed || request != music.videoRequest) return false;
    if (_visible()) return true;
    music.hideVideo(request, player: this);
    return false;
  }

  void _failed() {
    if (_canRun()) music.videoUnavailable(request);
  }

  Future<void> _initialize(ValueChanged<WebViewController> show) async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!_canRun()) return;
      // YouTube requires the installed app ID as the HTTPS referrer for
      // bundled HTML. loadHtmlString supplies it as the document's base URL.
      final appId = info.packageName.trim().toLowerCase();
      if (appId.isEmpty) {
        music.videoUnavailable(request, external: true);
        return;
      }
      final origin = Uri.https(appId, '').origin;
      final params = WebViewPlatform.instance is WebKitWebViewPlatform
          ? WebKitWebViewControllerCreationParams(
              allowsInlineMediaPlayback: true,
              mediaTypesRequiringUserAction: const {},
            )
          : const PlatformWebViewControllerCreationParams();
      final web = WebViewController.fromPlatformCreationParams(params);
      _controller = web;
      show(web);
      final platform = web.platform;
      if (platform is AndroidWebViewController) {
        await platform.setMediaPlaybackRequiresUserGesture(false);
      }
      await web.setJavaScriptMode(JavaScriptMode.unrestricted);
      await web.addJavaScriptChannel('NovaPlayer', onMessageReceived: _receive);
      await web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (!request.isMainFrame ||
                request.url == 'about:blank' ||
                request.url == origin ||
                request.url == '$origin/') {
              return NavigationDecision.navigate;
            }
            final destination = Uri.tryParse(request.url);
            if (!_closed &&
                destination != null &&
                destination.isScheme('https') &&
                destination.userInfo.isEmpty &&
                destination.port == 443 &&
                destination.host.isNotEmpty) {
              unawaited(_openExternal(destination));
            }
            return NavigationDecision.prevent;
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true) _failed();
          },
        ),
      );
      if (_closed) return;
      await WidgetsBinding.instance.endOfFrame;
      if (!_canRun()) return;
      await web.loadHtmlString(
        _document(origin, track.id, music.position.value ~/ 1000),
        baseUrl: '$origin/',
      );
    } on Exception {
      _failed();
    }
  }

  Future<void> _openExternal(Uri uri) async {
    // Respect links in the official iframe (including ads). They must leave
    // the player WebView, never replace the document with the JS bridge.
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      // The full player also exposes a stable link to the original video.
    }
    _failed();
  }

  void _receive(JavaScriptMessage message) {
    if (!_canRun()) return;
    final payload = message.message;
    if (payload.startsWith('rates:')) {
      music.videoRates(
        this,
        payload
            .substring(6)
            .split(',')
            .map(double.tryParse)
            .whereType<double>()
            .toList(),
      );
      return;
    }
    if (payload.startsWith('rate:')) {
      final rate = double.tryParse(payload.substring(5));
      if (rate != null) music.videoRateChanged(this, rate);
      return;
    }
    switch (message.message) {
      case 'error':
        _failed();
      case 'external':
        music.videoUnavailable(request, external: true);
      case 'ready':
        if (_ready) return;
        _ready = true;
        music.videoReady(this);
      case 'blocked':
        music.videoUpdate(this, 2, music.position.value, music.duration);
      default:
        final values = message.message.split(':');
        if (values.length != 3) return;
        final state = int.tryParse(values[0]);
        final offset = int.tryParse(values[1]);
        final duration = int.tryParse(values[2]);
        if (state == null ||
            offset == null ||
            duration == null ||
            !const {-1, 0, 1, 2, 3, 5}.contains(state))
          return;
        music.videoUpdate(this, state, offset, duration);
    }
  }

  @override
  Future<void> setRate(double rate) =>
      _controller!.runJavaScript('void player.setPlaybackRate($rate)');

  @override
  Future<void> play() async {
    if (_canRun()) await _controller!.runJavaScript('void player.playVideo()');
  }

  @override
  Future<void> pause() =>
      _controller!.runJavaScript('void player.pauseVideo()');

  @override
  Future<void> seek(int milliseconds) => _controller!.runJavaScript(
    'void player.seekTo(${milliseconds / 1000},true)',
  );

  @override
  Future<void> setVolume(double volume) =>
      _controller!.runJavaScript('void fadeVolume($volume)');

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final web = _controller;
    if (web == null) return;
    try {
      // Replace even a still-loading document; no onReady can resume it.
      await web
          .loadHtmlString('<!doctype html>')
          .timeout(const Duration(seconds: 2));
    } on Exception {
      // A platform view already disposed by the OS no longer has a document.
    }
  }
}

String _document(String origin, String id, int start) =>
    '''<!DOCTYPE html>
<html><head>
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body,#player {margin:0;width:100%;height:100%;border:0}</style>
</head><body><div id="player"></div>
<script>
let player, timer, originalVolume;
function fadeVolume(gain) {
  if (originalVolume === undefined) originalVolume = player.getVolume();
  player.setVolume(Math.round(originalVolume * gain));
  if (gain === 1) originalVolume = undefined;
}
const send = message => NovaPlayer.postMessage(message);
document.addEventListener('visibilitychange', () => {
  if (document.hidden && player && typeof player.pauseVideo === 'function') {
    player.pauseVideo();
  }
});
function report(state) {
  if (state === YT.PlayerState.PLAYING && document.hidden) {
    player.pauseVideo();
    return;
  }
  const url = player.getVideoUrl();
  if (state === YT.PlayerState.PLAYING && url && new URL(url).searchParams.get('v') !== ${jsonEncode(id)}) {
    player.pauseVideo();
    send('error');
    return;
  }
  send([state, Math.round(player.getCurrentTime()*1000) || 0,
               Math.round(player.getDuration()*1000) || 0].join(':'));
}
function onYouTubeIframeAPIReady() {
  player = new YT.Player('player', {
    videoId: ${jsonEncode(id)}, width: '100%', height: '100%',
    playerVars: {origin: ${jsonEncode(origin)}, controls: 1, playsinline: 1, start: $start},
    events: {
      onReady: () => {
        send('rates:' + player.getAvailablePlaybackRates().join(','));
        send('ready');
      },
      onPlaybackRateChange: event => send('rate:' + event.data),
      onError: event => {
        clearInterval(timer);
        // Invalid, removed, restricted and unidentified embeds cannot be
        // recovered by replaying the same iframe. Keep YouTube's watch link.
        send([2, 100, 101, 150, 153].includes(event.data) ? 'external' : 'error');
      },
      onAutoplayBlocked: () => send('blocked'),
      onStateChange: event => {
        clearInterval(timer);
        if (event.data === YT.PlayerState.PLAYING) {
          send('rates:' + player.getAvailablePlaybackRates().join(','));
        }
        report(event.data);
        // WebView can delay state-change events on a busy render thread. Keep
        // sampling through buffering so a recovered player isn't timed out.
        if (event.data === YT.PlayerState.PLAYING || event.data === YT.PlayerState.BUFFERING) {
          timer = setInterval(() => {
            const state = player.getPlayerState();
            if (state !== YT.PlayerState.PLAYING && state !== YT.PlayerState.BUFFERING) {
              clearInterval(timer);
            }
            report(state);
          }, 250);
        }
      }
    }
  });
}
</script>
<script src="https://www.youtube.com/iframe_api" onerror="send('error')"></script>
</body></html>''';

class MusicVideoFallback extends StatelessWidget {
  const MusicVideoFallback({
    super.key,
    required this.track,
    required this.external,
    required this.tooSmall,
  });
  final MusicTrack track;
  final bool external;
  final bool tooSmall;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FilledButton.icon(
              onPressed: () => openTrackSource(context, track),
              icon: const AppIcon(Icons.open_in_new_rounded, size: 18),
              label: Text(loc.musicWatchYouTube),
            ),
            const SizedBox(height: AppSpacing.sm),
            Semantics(
              liveRegion: true,
              child: Text(
                tooSmall
                    ? loc.musicYouTubeTooSmall
                    : external
                    ? loc.musicYouTubeExternal
                    : loc.musicUnavailable,
                style: context.appColors.typography.bodySub,
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:kumaanime/core/auth/services/google_session.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/providers/youtube_data_api.dart';
import 'package:kumaanime/core/music/repositories/music_repository.dart';

const _reauthorize = YouTubeApiException(
  YouTubeApiErrorKind.authenticationRequired,
);

YouTubeApiException? _authorizationFailure(Exception error) => switch (error) {
  GoogleSignInException(code: GoogleSignInExceptionCode.canceled) => null,
  NovaGoogleUnavailable() ||
  GoogleSignInException(
    code: GoogleSignInExceptionCode.clientConfigurationError ||
        GoogleSignInExceptionCode.providerConfigurationError,
  ) => const YouTubeApiException(YouTubeApiErrorKind.notConfigured),
  _ => _reauthorize,
};

abstract interface class PlaylistAuthorization {
  String get email;
  Stream<void> get invalidated;
  Future<String> token({required bool interactive});
  Future<void> clear(String rejectedToken);
}

class _GooglePlaylistAuthorization implements PlaylistAuthorization {
  _GooglePlaylistAuthorization(this._account);
  static const _scopes = ['https://www.googleapis.com/auth/youtube.readonly'];
  final GoogleSignInAccount _account;

  static Future<PlaylistAuthorization> connect() async {
    await initializeNovaGoogle();
    final google = GoogleSignIn.instance;
    if (!google.supportsAuthenticate()) throw const NovaGoogleUnavailable();
    // On iOS Google Sign-In has a single current identity. Never sign out a
    // Drive user to change it. Android binds requests to the selected account.
    final current = Platform.isIOS
        ? await google.attemptLightweightAuthentication()
        : null;
    return _GooglePlaylistAuthorization(current ?? await google.authenticate());
  }

  @override
  String get email => _account.email;

  @override
  Stream<void> get invalidated => GoogleSignIn.instance.authenticationEvents
      .where(
        (event) =>
            event is! GoogleSignInAuthenticationEventSignIn ||
            event.user.id != _account.id,
      )
      .map<void>((_) {});

  @override
  Future<String> token({required bool interactive}) async {
    final client = _account.authorizationClient;
    var auth = await client.authorizationForScopes(_scopes);
    if (auth == null && interactive) {
      auth = await client.authorizeScopes(_scopes);
    }
    if (auth == null || auth.accessToken.isEmpty) throw _reauthorize;
    return auth.accessToken;
  }

  @override
  Future<void> clear(String rejectedToken) => _account.authorizationClient
      .clearAuthorizationToken(accessToken: rejectedToken);
}

/// One read-only, foreground browsing session. No account, access token or
/// private playlist is written to the shared music library or metadata cache.
class MusicPlaylistService extends ChangeNotifier {
  MusicPlaylistService(
    this._repository, {
    Future<PlaylistAuthorization> Function()? authorize,
  }) : _authorize = authorize ?? _GooglePlaylistAuthorization.connect;

  final MusicRepository _repository;
  final Future<PlaylistAuthorization> Function() _authorize;
  PlaylistAuthorization? _authorization;
  StreamSubscription<void>? _events;
  Completer<void>? _request;
  bool _connected = false;
  String? _selectedId;
  Object? _error;
  List<MusicAlbum> _albums = const [];
  MusicAlbum? _detail;

  bool get loading => _request != null;
  bool get connected => _connected;
  String? get account => _authorization?.email;
  Object? get error => _error;
  List<MusicAlbum> get albums => _albums;
  MusicAlbum? get detail => _detail;
  bool get viewingDetail => _selectedId != null;

  Future<void> selectAccount() async {
    if (loading || _authorization != null) return;
    final request = _request = Completer<void>();
    _error = null;
    notifyListeners();
    try {
      final authorization = await _authorize();
      if (request.isCompleted) return;
      _authorization = authorization;
      _events = authorization.invalidated.listen(
        (_) => unlink(),
        onError: (Object _) => unlink(),
      );
    } on Exception catch (error) {
      if (request.isCompleted) return;
      _error = _authorizationFailure(error);
    } finally {
      if (!request.isCompleted) {
        _request = null;
        notifyListeners();
      }
    }
  }

  Future<void> connect() async {
    if (loading || _authorization == null || _connected) return;
    await _load(connecting: true);
  }

  Future<void> refresh() async {
    if (loading || !_connected) return;
    await _load();
  }

  Future<void> open(String id) async {
    if (loading || !_albums.any((album) => album.id == id)) return;
    _selectedId = id;
    await _load();
  }

  void back() {
    if (!viewingDetail) return;
    _cancel();
    _selectedId = null;
    _detail = null;
    _error = null;
    notifyListeners();
  }

  void _cancel() {
    _request?.complete();
    _request = null;
  }

  Future<void> _load({bool connecting = false}) async {
    final request = _request = Completer<void>();
    _error = null;
    _detail = null;
    final id = _selectedId;
    if (id == null) _albums = const [];
    notifyListeners();
    try {
      final auth = _authorization!;
      var access = await auth.token(interactive: connecting);
      if (request.isCompleted) return;
      _connected = true;
      try {
        await _read(request, id, access);
      } on YouTubeApiException catch (error) {
        if (request.isCompleted) return;
        if (error.kind != YouTubeApiErrorKind.authenticationRequired) rethrow;
        await auth.clear(access);
        if (request.isCompleted) return;
        access = await auth.token(interactive: false);
        if (request.isCompleted) return;
        await _read(request, id, access);
      }
    } on Exception catch (error) {
      if (request.isCompleted) return;
      if (error is YouTubeApiException &&
          error.kind != YouTubeApiErrorKind.authenticationRequired &&
          error.kind != YouTubeApiErrorKind.accessDenied) {
        if (id != null && error.kind == YouTubeApiErrorKind.notFound) {
          _albums = _albums
              .where((album) => album.id != id)
              .toList(growable: false);
        }
        _error = error;
      } else {
        _reset();
        // Do not keep platform exception details: they may include an email.
        _error = _authorizationFailure(error);
        notifyListeners();
      }
    } finally {
      if (!request.isCompleted) {
        _request = null;
        notifyListeners();
      }
    }
  }

  Future<void> _read(Completer<void> request, String? id, String access) async {
    if (id == null) {
      final albums = await _repository.accountPlaylists(
        access,
        abortTrigger: request.future,
      );
      if (!request.isCompleted) _albums = albums;
    } else {
      final detail = await _repository.accountPlaylist(
        id,
        access,
        abortTrigger: request.future,
      );
      if (request.isCompleted) return;
      if (detail == null || detail.id != id) {
        throw const YouTubeApiException(YouTubeApiErrorKind.notFound);
      }
      _detail = detail;
    }
  }

  void _reset() {
    _cancel();
    unawaited(_events?.cancel());
    _events = null;
    _authorization = null;
    _albums = const [];
    _detail = null;
    _selectedId = null;
    _connected = false;
    _error = null;
  }

  void unlink() {
    _reset();
    notifyListeners();
  }

  @override
  void dispose() {
    _reset();
    super.dispose();
  }
}

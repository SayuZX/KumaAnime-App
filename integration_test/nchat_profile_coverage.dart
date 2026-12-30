part of 'nchat_media_device.dart';

nova.AuthProvider? _authProvider;
final _panels = <String, Widget>{};
final _activePanel = ValueNotifier(0);
const _noteText = 'Catatan pribadi QA';

Future<void> _showOwner() async {
  final provider = _authProvider ??= nova.AuthProvider(AuthRepositoryImpl(
    UserRepository(),
    verifySecondFactor: (_) => throw StateError('Unexpected second factor'),
  ));
  await provider.initialize();
  if (provider.user?.uid != _uid || !provider.isLoggedIn) throw StateError('profile owner');
  await _draw(ChangeNotifierProvider.value(value: provider, child: const AndroidAccountPage()));
  final scroll = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
  await _visible(scroll);
  // The profile restores its last visible tab and offset after returning from notes.
  _driver.state<ScrollableState>(scroll).position.jumpTo(0);
  await _visible(find.byType(NChatProfileHeader));
}

Future<Conversation> _conversation(String room) async {
  final row = await NovaStore.instance.doc('chats/$room').get(serverOnly: true);
  return Conversation.fromMap(row.data()!, room);
}

Future<void> _mountProfiles(_Data command) async {
  final id = command['id'] as String;
  final room = command['room'] as String;
  _panels
    ..clear()
    ..addAll({
      'visitor': AndroidUserProfilePage(peerUid: id, peerInfo: const {}),
      'contact': NChatInfoPage(conversation: await _conversation(room)),
      'room': AndroidChatRoomPage(conversationId: room, peerInfo: {'uid': id}),
      'friends': const AndroidFriendsPage(),
      for (final name in ['group', 'community'])
        name: AndroidGroupInfoPage(conversation: await _conversation(name)),
      'clan': const AndroidClanDetailPage(clanId: 'reading'),
      'leaderboard': const NovaLeaderboard(),
    });
  _activePanel.value = 0;
  await _draw(HeroMode(
    enabled: false,
    child: ValueListenableBuilder<int>(
      valueListenable: _activePanel,
      builder: (_, selected, _) => IndexedStack(
        index: selected,
        children: [
          for (final panel in _panels.entries)
            KeyedSubtree(key: ValueKey('qa-${panel.key}'), child: panel.value),
        ],
      ),
    ),
  ));
}

/// Inspect the photo that reached paint, not just the cached profile document.
_Data _portraits(String id, String expected) {
  final result = <String, String>{};
  for (final name in _panels.keys) {
    final panel = find.byKey(ValueKey('qa-$name'), skipOffstage: false);
    final photos = find.descendant(
      of: panel,
      matching: find.byType(AvatarPhoto, skipOffstage: false),
      skipOffstage: false,
    ).evaluate().where((e) => e.findAncestorWidgetOfExactType<FluentAvatar>()?.userId == id);
    result[name] = photos.isEmpty ? 'missing' : photos.every((e) =>
      (e.widget as AvatarPhoto).imageUrl == expected) ? 'current' : 'stale';
  }
  return {'screens': result};
}

Future<_Data> _uploadProfile(_Data command) async {
  final banner = command['banner'] == true;
  final source = XFile.fromData(base64Decode(command['bytes']), mimeType: 'image/jpeg', name: 'profile.jpg');
  final loc = AppLocalizations.of(_view.currentContext!);
  final pending = Navigator.of(_view.currentContext!).push<ProfileImage>(
    MaterialPageRoute(builder: (_) => ProfileCropPage(file: source, banner: banner)),
  );
  await _visible(find.byWidgetPredicate((w) => w is AppButton && w.label == loc.pcFitCover && w.onPressed != null));
  await _tap(find.text(loc.pcFitCover));
  final image = (await pending.timeout(const Duration(seconds: 15)))!;
  final ref = await image.uploadObject(_uid, (_) {});
  final reused = await image.uploadObject(_uid, (_) => throw StateError('duplicate upload'));
  if (ref.fullPath != reused.fullPath) throw StateError('duplicate object');
  try {
    await image.uploadObject(command['peer'], (_) {});
    throw StateError('cross-account upload');
  } on FormatException catch (error) {
    if (error.message != 'account_changed') rethrow;
  }
  final local = Uri.parse(await ref.getDownloadURL());
  if (local.host != '127.0.0.1' || local.port != 9199) throw StateError('non-local storage');
  // Store the normal HTTPS form. _Loopback routes reads to this same object.
  final url = Uri.https('firebasestorage.googleapis.com', '/v0/b/${ref.bucket}/o/', local.queryParameters)
      .replace(pathSegments: ['v0', 'b', ref.bucket, 'o', ref.fullPath]).toString();
  final social = SocialService.instance;
  final draft = await social.profileForEditing();
  if (banner) {
    draft.banner = url;
  } else {
    draft.avatar = url;
  }
  if (!await social.saveUserProfile(draft)) throw StateError('profile write');
  return {'path': ref.fullPath, 'url': url, 'hash': sha256.convert(image.bytes).toString()};
}

Future<_Data> _coverage(_Data command) async {
  final id = command['id'] as String? ?? '';
  final loc = AppLocalizations.of(_view.currentContext!);
  final lock = DeviceProtection.instance;
  switch (command['step']) {
    case 'account':
      await _showOwner();
      return {};
    case 'upload':
      return _uploadProfile(command);
    case 'viewObject':
      final ref = FirebaseStorage.instance.ref(command['path'] as String);
      final bytes = await ref.getData(2 * 1024 * 1024);
      if (bytes == null) throw StateError('empty object');
      try {
        await ref.delete();
        throw StateError('foreign deletion');
      } on FirebaseException catch (error) {
        if (error.code != 'unauthorized') rethrow;
      }
      return {'hash': sha256.convert(bytes).toString()};
    case 'remove':
      final previous = SocialService.instance.avatar;
      final stored = FirebaseStorage.instance.ref(Uri.parse(previous).pathSegments.last);
      final saved = Navigator.of(_view.currentContext!).push<bool>(MaterialPageRoute(builder: (_) => const EditProfilePage()));
      await _tap(find.descendant(of: find.byType(EditProfilePage), matching: find.byType(NovaProfileAvatar)));
      await _tap(find.text(loc.restoreDefaultAvatar));
      await _tap(find.text(loc.epSaveChanges));
      if (await saved.timeout(const Duration(seconds: 25)) != true) throw StateError('removal cancelled');
      try {
        await stored.getMetadata();
        throw StateError('old image retained');
      } on FirebaseException catch (error) {
        if (error.code != 'object-not-found') rethrow;
      }
      return {'avatar': SocialService.instance.avatar};
    case 'requests':
      final room = command['room'] as String;
      await _draw(MessageRequestsPage(uid: _uid));
      await _tap(find.byKey(ValueKey(room)));
      await _tap(find.text(loc.homeAccept));
      await _visible(find.byType(NChatVoiceRecorder));
      Navigator.of(_view.currentContext!).pop();
      await _visible(find.text(loc.homeNoRequests));
      return {'accepted': _settings.list('acceptedRequests').contains(room)};
    case 'groups':
      await _draw(AndroidUserProfilePage(key: UniqueKey(), peerUid: id, peerInfo: const {}, initialTab: ProfileTab.groups));
      return {};
    case 'memberships':
      return {
        'hidden': find.text(loc.spHidden).evaluate().isNotEmpty,
        for (final title in (command['names'] as List).cast<String>())
          title: find.text(title).evaluate().isNotEmpty,
      };
    case 'access':
      return {'saved': await _settings.update({'friendsPrivacy': command['mode']})};
    case 'invite':
      await _draw(const AndroidClanInvitePage(token: 'qa-reading-invite'));
      await _visible(find.text(loc.ncJoinClan));
      return {};
    case 'mount':
      await _mountProfiles(command);
      return {};
    case 'portraits':
      return _portraits(id, command['expected']);
    case 'panel':
      final index = _panels.keys.toList().indexOf(command['name']);
      if (index < 0) throw StateError('missing panel');
      _activePanel.value = index;
      await _driver.pump(const Duration(milliseconds: 350));
      return {};
    case 'photoReady':
      final faces = find.byWidgetPredicate((widget) => widget is AvatarPhoto && widget.imageUrl == command['expected']);
      final pixels = find.descendant(of: faces, matching: find.byType(RawImage));
      return {'decoded': pixels.evaluate().any((element) => (element.widget as RawImage).image != null)};
    case 'header':
      final cover = find.byType(NovaProfileBanner);
      await _visible(cover);
      final rect = _driver.getRect(cover);
      return {'left': rect.left, 'width': rect.width, 'screen': MediaQuery.sizeOf(_view.currentContext!).width};
    case 'release':
      await _draw(const Scaffold());
      _panels.clear();
      return {};
    case 'noteSeed':
      await Hive.box(HiveBox.kumaanime.boxName).put('note_$_uid', _noteText);
      return {};
    case 'noteSave':
      final note = find.byKey(ValueKey(('note', _uid)));
      final scroll = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
      await _driver.scrollUntilVisible(note, 360, scrollable: scroll, maxScrolls: 18);
      await _tap(find.text(_noteText));
      await _tap(find.text(loc.profileNoteSave));
      return {};
    case 'noteRead':
      final note = await SocialService.instance.watchPrivateNote(_uid).first;
      return {'saved': note.saved == _noteText, 'local': Hive.box(HiveBox.kumaanime.boxName).containsKey('note_$_uid')};
    case 'noteDenied':
      try {
        await NovaStore.instance.doc('users/$id/private/profile').get(serverOnly: true);
        return {'denied': false};
      } on FirebaseException catch (error) {
        return {'denied': error.code == 'permission-denied'};
      }
    case 'lock':
      await lock.bind(_uid);
      await lock.save(_uid, const LockPolicy(app: true, chat: true, recents: true));
      lock.background(true);
      final hidden = lock.obscured;
      lock.background(false);
      return {'hidden': hidden, 'locked': lock.locked(chat: false)};
    case 'restoredLock':
      await lock.bind(_uid);
      return {'locked': lock.locked(chat: false), 'chat': lock.locked(chat: true), 'secure': lock.policy.recents};
    case 'unlock':
      final success = await lock.verify(loc.ahSessions, unlock: true);
      if (!success || lock.locked(chat: false) || lock.locked(chat: true)) throw StateError('locked');
      lock.closeChat();
      final separate = lock.locked(chat: true) && !lock.locked(chat: false);
      await lock.save(_uid, const LockPolicy());
      return {'separate': separate, 'protected': await DeviceProtection.isProtected(_uid)};
    case 'icon':
      final icons = LauncherIconService.instance;
      final active = await icons.canCustomize();
      if (command['apply'] case final String name) {
        if (!active && name != 'default') {
          try {
            await icons.apply(name);
            throw StateError('premium access bypassed');
          } on PlatformException catch (error) {
            if (error.code != 'subscription_required') rethrow;
          }
        } else {
          await _draw(const Scaffold(body: SafeArea(child: SingleChildScrollView(child: AppIconSection()))));
          await _visible(find.byWidgetPredicate((widget) => widget is AppHelperText &&
              widget.text == (active ? loc.appIconSubscriberActive : loc.appIconSubscriberOnly)));
          await _tap(find.text(name == 'default' ? loc.appIconDefault : 'Mint'));
          await _visible(find.text(loc.appIconChanged));
          AppNotification.dismiss();
        }
      }
      return {'active': active, 'selection': await icons.selection()};
    case 'support':
      final service = SupportChatService.instance;
      final room = id.isEmpty ? (await service.openConversation()).id : id;
      if (command['message'] case String body) {
        await service.sendText(room, clientMessageId: command['clientId'], text: body);
      }
      final snapshot = await service.watchState(room).firstWhere((state) =>
          state.messages.isNotEmpty && state.messages.first.id == command['clientId'] &&
          state.waitingForStaff == (command['clientId'] == 'question')).timeout(const Duration(seconds: 15));
      return {'id': room, 'waiting': snapshot.waitingForStaff, 'count': snapshot.messages.length,
        'answer': snapshot.messages.first.text};
    case 'sticker':
      final local = File('${_root.path}/qa-sticker.webm');
      await local.writeAsBytes(base64Decode(command['bytes']), flush: true);
      final box = Hive.box(HiveBox.kumaanime.boxName);
      await box.put('sticker_local_cache', {'qa': local.path});
      await _draw(const Scaffold(body: Center(child: NChatRemoteSticker(reference: 'tg:qa'))));
      final video = find.byType(VideoPlayer);
      await _visible(video);
      final player = _driver.widget<VideoPlayer>(video).controller;
      final deadline = DateTime.now().add(const Duration(seconds: 12));
      while (player.value.position.inMilliseconds < 50) {
        if (DateTime.now().isAfter(deadline)) throw StateError('no sticker frames');
        await _driver.pump(const Duration(milliseconds: 100));
      }
      final width = player.value.size.width;
      if (!await _settings.update({'animateStickers': false})) throw StateError('save animation preference');
      await _driver.pump(const Duration(milliseconds: 350));
      final paused = !player.value.isPlaying;
      if (!await _settings.update({'animateStickers': true})) throw StateError('restore animation preference');
      await _driver.pump(const Duration(milliseconds: 350));
      final playing = player.value.isPlaying;
      await _draw(const Scaffold());
      return {'width': width, 'paused': paused, 'playing': playing};
    case 'camera':
      await _tap(find.byTooltip(loc.ncCamera));
      return {};
    case 'cancelPreview':
      await _visible(find.byTooltip(loc.ncAttachSendCount('1')));
      Navigator.of(_view.currentContext!).pop();
      await _visible(find.byType(NChatVoiceRecorder));
      return {};
    default:
      throw ArgumentError('unknown coverage step');
  }
}

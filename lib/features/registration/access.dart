import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/auth/services/roleGate.dart';
import 'package:kumaanime/core/messages/chatPolicyService.dart';
import 'package:kumaanime/core/messages/nchatService.dart';
import 'package:kumaanime/core/messages/telegramStickerService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';

import 'checkpoint.dart';
import 'verification.dart';

enum ChatEntry {
  checking,
  error,
  unsupported,
  guest,
  linking,
  welcome,
  locked,
  onboarding,
  ready,
}

typedef ChatDestination = ({ChatEntry entry, RegistrationStage? stage});

/// The inbox, settings, invitations and initial registration all enter through
/// the same account gates. Never use a cached handle as proof of completion.
class ChatRegistrationAccess {
  const ChatRegistrationAccess();

  bool get supported =>
      FirebaseBootstrap.supportsMobile && FirebaseBootstrap.initialized;
  String? get uid => NChatService.instance.uid;
  Stream<String?> get sessions => FirebaseAuth.instance
      .userChanges()
      .map((user) => user == null || user.isAnonymous ? null : user.uid)
      .distinct();
  Stream<String> get completions => NChatService.instance.completed;
  UserProfile get profile => SocialService.instance.profile;

  void reset() {
    NChatService.instance.reset();
    RoleGate.instance.invalidate();
  }

  Future<RegistrationStatus> status(String owner) =>
      NChatService.instance.load(owner);

  Future<bool> allowed(String owner) async {
    final social = SocialService.instance;
    if (!social.isReady ||
        social.memberUid != owner ||
        social.profile.anonymous)
      await social.init();
    if (!social.isReady ||
        social.memberUid != owner ||
        social.profile.anonymous) {
      throw const RegistrationFailure('network');
    }
    return RoleGate.instance.canUsePrivateChat();
  }

  Future<bool> accept(String owner) async =>
      uid == owner && await ChatPolicyService.instance.accept() && uid == owner;

  Future<void> activate(String owner) => NChatService.instance.activate(owner);

  Future<void> prepare(String owner) =>
      NChatService.instance.initializeInbox(owner);

  void ready(String owner, RegistrationStatus profile) {
    NChatService.instance.inboxReady(owner, profile);
    TelegramStickerService.instance.restoreFromCloudOnce();
  }

  Future<void> advance(String owner, RegistrationStage stage) =>
      NChatService.instance.advance(owner, stage);

  Future<ChatDestination> evaluate(
    String owner, {
    required bool Function() active,
  }) async {
    void ensureCurrent() {
      if (!active() || uid != owner)
        throw const RegistrationFailure('account-changed');
    }

    final state = await status(owner);
    ensureCurrent();
    if (state.stage == RegistrationStage.linking)
      return (entry: ChatEntry.linking, stage: null);
    final canChat = await allowed(owner);
    ensureCurrent();
    if (!canChat) return (entry: ChatEntry.locked, stage: null);
    if (!state.policyAccepted) return (entry: ChatEntry.welcome, stage: null);
    if (state.stage == RegistrationStage.profile &&
        state.handle.isNotEmpty &&
        !state.needsMarker) {
      await activate(owner);
      ensureCurrent();
      final saved = await status(owner);
      ensureCurrent();
      if (!saved.done) throw const RegistrationFailure('network');
      ready(owner, saved);
      return (entry: ChatEntry.ready, stage: null);
    }
    if (!state.done) {
      if (state.needsMarker) await advance(owner, RegistrationStage.profile);
      return (entry: ChatEntry.onboarding, stage: state.stage);
    }
    await prepare(owner);
    ensureCurrent();
    ready(owner, state);
    return (entry: ChatEntry.ready, stage: null);
  }
}

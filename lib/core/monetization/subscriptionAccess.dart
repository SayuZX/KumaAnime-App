import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/auth/services/roleGate.dart';
import 'package:kumaanime/core/monetization/remoteFlags.dart';

class SubscriptionAccessState {
  final bool visible;
  final bool tester;

  const SubscriptionAccessState({required this.visible, required this.tester});

  static const hidden = SubscriptionAccessState(visible: false, tester: false);

  static SubscriptionAccessState evaluate({
    required bool enabled,
    required List<String> testerIds,
    required List<String> testerRoles,
    required String? uid,
    required String? email,
    required String role,
    required bool signedIn,
  }) {
    if (!signedIn || uid == null) return hidden;
    final tester = testerIds.contains(uid) ||
        (email != null && testerIds.any((id) => id.toLowerCase() == email.toLowerCase())) ||
        testerRoles.any((value) => value.toLowerCase() == role.toLowerCase());
    return SubscriptionAccessState(visible: enabled || tester, tester: tester);
  }

  @override
  bool operator ==(Object other) =>
      other is SubscriptionAccessState &&
      other.visible == visible &&
      other.tester == tester;

  @override
  int get hashCode => Object.hash(visible, tester);
}

class SubscriptionAccess {
  SubscriptionAccess._();

  static final SubscriptionAccess instance = SubscriptionAccess._();

  final ValueNotifier<SubscriptionAccessState> state = ValueNotifier(
    SubscriptionAccessState.hidden,
  );

  StreamSubscription<User?>? _authSub;
  (String, bool)? _identity;
  int _revision = 0;

  void start() {
    if (_authSub != null) return;
    RemoteFlags.instance.revision.addListener(refresh);
    _authSub = FirebaseAuth.instance.userChanges().listen(
      (user) {
        final identity = user == null ? null : (user.uid, user.isAnonymous);
        if (identity != _identity) {
          _identity = identity;
          state.value = SubscriptionAccessState.hidden;
          RoleGate.instance.invalidate();
          RemoteFlags.instance.setIdentity(user?.uid);
        }
        refresh();
      },
      onError: (Object _) {
        _revision++;
        state.value = SubscriptionAccessState.hidden;
      },
    );
  }

  Future<void> refresh() async {
    final revision = ++_revision;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) {
      state.value = SubscriptionAccessState.hidden;
      return;
    }
    final flags = RemoteFlags.instance;
    final role = await RoleGate.instance.fetchRole();
    final current = FirebaseAuth.instance.currentUser;
    if (revision != _revision ||
        current == null ||
        current.uid != user.uid ||
        current.isAnonymous)
      return;
    state.value = SubscriptionAccessState.evaluate(
      enabled: flags.subscriptionPageEnabled,
      testerIds: flags.subscriptionTesterIds,
      testerRoles: flags.subscriptionTesterRoles,
      uid: current.uid,
      email: current.emailVerified ? current.email : null,
      role: role,
      signedIn: true,
    );
  }
}

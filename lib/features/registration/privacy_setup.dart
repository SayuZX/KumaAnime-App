import 'dart:async';

import 'package:hive/hive.dart' show HiveError;
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/notifications/pushNotificationService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/media/media_session.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:material_ui/material_ui.dart';

import 'components.dart';
import 'registration_privacy.dart';

Future<void> offerRegistrationRestore(BuildContext context, String uid) =>
    MediaSession.instance.registrationRestore(context, uid);

class NChatPrivacySelector extends StatefulWidget {
  const NChatPrivacySelector({
    super.key,
    required this.uid,
    required this.onContinue,
  });
  final String uid;
  final VoidCallback onContinue;

  @override
  State<NChatPrivacySelector> createState() => _NChatPrivacySelectorState();
}

class _NChatPrivacySelectorState extends State<NChatPrivacySelector> {
  RegistrationPrivacy? _privacy;
  bool _busy = true;
  bool _failed = false;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(NChatPrivacySelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid) {
      _privacy = null;
      _busy = true;
      _failed = false;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final uid = widget.uid;
    final ticket = ++_revision;
    final account = NChatAccountService.instance;
    RegistrationPrivacy? privacy;
    try {
      if (!account.isLoadedFor(uid) || NChatSettings.instance.owner != uid) {
        await account.load();
      }
      if (!mounted || ticket != _revision) return;
      if (account.isLoadedFor(uid)) {
        privacy = await RegistrationPrivacy.load(uid, NChatSettings.instance);
      }
    } on Exception {
      privacy = null;
    } on HiveError {
      privacy = null;
    }
    if (!mounted || ticket != _revision) return;
    setState(() {
      _busy = false;
      _failed = privacy == null;
      _privacy = privacy;
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    final draft = _privacy;
    setState(() {
      _busy = true;
      _failed = false;
    });
    if (draft == null) return _load();
    bool saved;
    try {
      saved = await draft.save();
    } on Exception {
      saved = false;
    }
    if (!mounted || draft != _privacy) return;
    setState(() {
      _busy = false;
      _failed = !saved;
    });
    if (saved) widget.onContinue();
  }

  Future<void> _choose(
    String field,
    String title,
    Map<String, String> choices,
  ) async {
    final draft = _privacy!;
    final choice = await AppBottomSheet.choose<String>(
      context,
      title: title,
      choices: choices,
      selected: draft.audience(field),
    );
    if (!mounted || draft != _privacy || choice == null || _busy) return;
    setState(() => draft.choose(field, choice));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final draft = _privacy;
    final labels = {
      'everyone': l.nsEveryone,
      'friends': l.nsFriendsOnly,
      'mutual': l.nsMutual,
      'selected': l.nsSelected,
      'nobody': l.nsNobody,
    };
    final fields = {
      'messagePrivacy': l.setupPrivacyMessages,
      RegistrationPrivacy.profile: l.setupPrivacyProfile,
      'lastSeenPrivacy': l.nsLastSeenPrivacy,
      'onlinePrivacy': l.nsOnlinePrivacy,
      'friendPrivacy': l.setupPrivacyRequests,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        NChatRegistrationHeader(
          title: l.setupPrivacyTitle,
          description: l.setupPrivacyBody,
        ),
        const SizedBox(height: AppSpacing.sectionGap),
        if (draft != null) ...[
          for (final entry in fields.entries)
            NChatSettingsRow(
              label: entry.value,
              value: labels[draft.audience(entry.key)] ?? l.setupPrivacyMixed,
              onTap: _busy
                  ? null
                  : () => _choose(entry.key, entry.value, {
                      for (final choice in labels.entries)
                        if ((choice.key != 'selected' || draft.hasSelected) &&
                            (entry.key != 'friendPrivacy' ||
                                choice.key != 'friends'))
                          choice.key: choice.value,
                    }),
            ),
          NChatSettingsToggle(
            label: l.nsSendReadReceipts,
            value: draft.receipts,
            onChanged: _busy
                ? null
                : (value) => setState(() => draft.receipts = value),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(l.setupPrivacyHint, style: colors.typography.bodySub),
        ],
        if (_failed)
          NChatRegistrationError(
            draft == null ? l.setupPrivacyLoadError : l.setupPrivacySaveError,
          ),
        const SizedBox(height: AppSpacing.xxxl),
        NChatRegistrationButton(
          label: _failed ? l.retry : l.cbContinue,
          loading: _busy,
          onPressed: _busy ? null : _submit,
        ),
      ],
    );
  }
}

class NChatPermissionStep extends StatefulWidget {
  const NChatPermissionStep({
    super.key,
    required this.onContinue,
    this.readPermission,
    this.requestPermission,
  });

  final VoidCallback onContinue;
  final Future<bool> Function()? readPermission;
  final Future<bool> Function()? requestPermission;

  @override
  State<NChatPermissionStep> createState() => _NChatPermissionStepState();
}

class _NChatPermissionStepState extends State<NChatPermissionStep> {
  bool _busy = false;
  bool _allowed = false;
  bool _denied = false;
  bool _advanced = false;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    bool allowed;
    try {
      allowed =
          await (widget.readPermission ??
              PushNotificationService.instance.notificationsAllowed)();
    } on Exception {
      // The OS or push service may not be available. Keep skip accessible.
      return;
    }
    if (mounted && allowed && !_advanced && !_busy && !_denied) {
      setState(() => _allowed = true);
    }
  }

  void _continue() {
    if (_advanced) return;
    _advanced = true;
    if (_busy) setState(() => _busy = false);
    widget.onContinue();
  }

  Future<void> _request() async {
    if (_busy || _advanced) return;
    setState(() => _busy = true);
    bool allowed;
    try {
      allowed =
          await (widget.requestPermission ??
              PushNotificationService.instance.enableNotifications)();
    } on Exception {
      allowed = false;
    }
    if (!mounted || _advanced) return;
    setState(() {
      _busy = false;
      _denied = !allowed;
      _allowed = allowed;
    });
    if (allowed) _continue();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final style = context.appColors.typography;
    final decided = _allowed || _denied;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        NChatRegistrationHeader(
          title: l.setupPermissionTitle,
          description: _allowed
              ? l.setupPermissionEnabled
              : l.setupPermissionBody,
        ),
        const SizedBox(height: AppSpacing.sectionGap),
        Text(l.setupPermissionOther, style: style.bodySub),
        const SizedBox(height: AppSpacing.md),
        Text(l.setupContacts, style: style.bodySub),
        if (_denied) ...[
          const SizedBox(height: AppSpacing.lg),
          Semantics(
            liveRegion: true,
            child: Text(l.setupPermissionDenied, style: style.bodyStrong),
          ),
        ],
        const SizedBox(height: AppSpacing.largeGap),
        NChatRegistrationButton(
          label: decided ? l.cbContinue : l.nsNotifications,
          loading: _busy,
          onPressed: _busy ? null : (decided ? _continue : _request),
        ),
        if (!decided) ...[
          const SizedBox(height: AppSpacing.sm),
          AppButton.text(label: l.setupSkip, onPressed: _continue),
        ],
      ],
    );
  }
}

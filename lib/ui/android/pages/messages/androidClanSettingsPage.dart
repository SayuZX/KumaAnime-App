import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/widgets/space_identity.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/social/clanService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanWidgets.dart';

class AndroidClanSettingsPage extends StatefulWidget {
  const AndroidClanSettingsPage({super.key, required this.clanId});

  final String clanId;

  @override
  State<AndroidClanSettingsPage> createState() =>
      _AndroidClanSettingsPageState();
}

class _AndroidClanSettingsPageState extends State<AndroidClanSettingsPage>
    with SpaceMediaDraft<AndroidClanSettingsPage> {
  final _owner = ChatService.instance.uid;
  StreamSubscription<Clan?>? _subscription;
  final _service = ClanService.instance;
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _motto = TextEditingController();
  String _emblem = '';
  bool _loading = true;
  Clan? _clan;
  Clan? _current;
  ClanPrivacy _privacy = ClanPrivacy.public;
  bool _autoAccept = false;
  bool _saving = false;
  String? _nameError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool get _sameSession => _owner != null && ChatService.instance.uid == _owner;
  bool get _leader => _sameSession && _current?.leaderUid == _owner;

  @override
  String get avatar => avatarDraft ?? _current?.iconUrl ?? '';

  @override
  String get banner => bannerDraft ?? _current?.bannerUrl ?? '';

  @override
  bool get canEditMedia => !_saving && _leader;

  void _load() {
    _subscription?.cancel();
    _subscription = _service
        .watchClan(widget.clanId)
        .listen(_onClan, onError: (Object error) => _onClan(null));
  }

  void _onClan(Clan? clan) {
    if (!mounted) return;
    setState(() {
      _loading = false;
      _current = clan;
      if (clan == null || !_leader || _clan != null) return;
      _clan = clan;
      _motto.text = clan.motto;
      _emblem = clan.emblem;
      _name.text = clan.name;
      _description.text = clan.description;
      _privacy = clan.privacy;
      _autoAccept = clan.autoAccept;
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _name.dispose();
    _description.dispose();
    _motto.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final loc = AppLocalizations.of(context);
    final clan = _clan;
    if (clan == null || !canEditMedia || editingBanner != null) return;
    final nameChanged = ClanService.cleanName(_name.text) != clan.name;
    if (nameChanged) {
      final issue = ClanService.checkName(_name.text);
      if (issue != null) {
        setState(() => _nameError = clanNameIssueText(loc, issue, tag: false));
        return;
      }
    }
    setState(() {
      _saving = true;
      _nameError = null;
    });
    try {
      await _service.update(
        clan.id,
        name: nameChanged ? _name.text : null,
        description: _description.text != clan.description
            ? _description.text
            : null,
        motto: _motto.text != clan.motto ? _motto.text : null,
        emblem: _emblem != clan.emblem ? _emblem : null,
        iconUrl: avatarDraft == _current?.iconUrl ? null : avatarDraft,
        bannerUrl: bannerDraft == _current?.bannerUrl ? null : bannerDraft,
        privacy: _privacy != clan.privacy ? _privacy : null,
        autoAccept:
            _privacy == ClanPrivacy.public && _autoAccept != clan.autoAccept
            ? _autoAccept
            : null,
      );
      if (!mounted || !_sameSession) return;
      AppNotification.success(loc.clanSaved);
      Navigator.of(context).maybePop();
    } catch (err) {
      if (!mounted || !_sameSession) return;
      final reason = ClanService.reasonOf(err);
      if (reason.startsWith('name_')) {
        setState(() => _nameError = clanErrorText(loc, err));
      } else {
        clanShowError(loc, err);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _disband() async {
    final loc = AppLocalizations.of(context);
    final clan = _clan;
    if (clan == null || !canEditMedia || editingBanner != null) return;
    final cfg = await _service.config();
    if (!mounted || !canEditMedia || editingBanner != null) return;
    final ok = await AppDialog.confirm(
      context,
      title: loc.clanDisband,
      body: loc.clanDisbandConfirm(cfg.disbandCooldownHours),
      confirmLabel: loc.clanDisband,
      danger: true,
    );
    if (!ok || !mounted || !canEditMedia || editingBanner != null) return;
    setState(() => _saving = true);
    try {
      await _service.disband(clan.id);
      if (!mounted || !_sameSession) return;
      AppNotification.success(loc.clanDisbanded);
      Navigator.of(context).maybePop();
    } catch (err) {
      if (mounted && _sameSession) clanShowError(loc, err);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    if (_loading || _current == null || !_leader) {
      return Scaffold(
        backgroundColor: palette.background,
        appBar: FluentAppBar(title: loc.clanSettings),
        body: _loading
            ? const Center(child: AppLoading())
            : _current == null
            ? ClanRetry(
                onRetry: () {
                  setState(() => _loading = true);
                  _load();
                },
              )
            : Center(child: Text(loc.clanErrNotLeader)),
      );
    }
    final enabled = canEditMedia && editingBanner == null;
    return SpaceEditorLayout(
      title: loc.clanSettings,
      name: _name.text.trim().isEmpty ? loc.ncClanName : _name.text.trim(),
      avatar: avatar,
      banner: banner,
      saving: _saving,
      showSave: true,
      onSave: enabled ? _save : null,
      onEdit: enabled ? editMedia : null,
      children: [
        AppTextField(
          controller: _name,
          onChanged: (_) => setState(() => _nameError = null),
          label: loc.ncClanName,
          hint: loc.clanNameHint,
          errorText: _nameError,
          maxLength: 24,
        ),
        const SizedBox(height: AppSpacing.md),
        ClanIdentityFields(
          motto: _motto,
          emblem: _emblem,
          onChanged: (value) => setState(() => _emblem = value),
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          controller: _description,
          label: loc.ncClanDescription,
          hint: loc.clanDescriptionHint,
          maxLines: 3,
          maxLength: 300,
        ),
        const SizedBox(height: AppSpacing.lg),
        FluentOverline(
          loc.clanPrivacy,
          padding: const EdgeInsets.only(bottom: 8),
        ),
        ClanPrivacySelector(
          value: _privacy,
          onChanged: (p) => setState(() => _privacy = p),
        ),
        if (_privacy == ClanPrivacy.public) ...[
          const SizedBox(height: AppSpacing.md),
          AppSurface(
            radius: AppRadius.lg,
            padding: EdgeInsets.zero,
            child: FluentSwitchTile(
              icon: AppIcons.userCheck01,
              title: loc.clanAutoAccept,
              description: loc.clanAutoAcceptDesc,
              value: _autoAccept,
              onChanged: (v) => setState(() => _autoAccept = v),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.xxl),
        AppButton.danger(
          label: loc.clanDisband,
          icon: AppIcons.delete02,
          expand: true,
          onPressed: enabled ? _disband : null,
        ),
      ],
    );
  }
}

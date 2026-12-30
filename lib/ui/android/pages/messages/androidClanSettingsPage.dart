import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kumaanime/core/messages/mediaUploadService.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/social/clanService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanWidgets.dart';

/// Shared image picker for clan icon and banner uploads.
class ClanImageField extends StatelessWidget {
  const ClanImageField({
    super.key,
    required this.url,
    required this.label,
    required this.busy,
    required this.onPick,
    this.banner = false,
    this.name = '',
  });

  final String url;
  final String label;
  final bool busy;
  final VoidCallback onPick;
  final bool banner;
  final String name;

  static Future<String?> pickAndUpload() async {
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (image == null) return null;
      final result = await MediaUploadService.uploadAvatar(image.path);
      return result.ok ? result.url : '';
    } on Exception {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final provider = fluentImageProvider(url);
    final overlay = busy
        ? Center(
            child: SizedBox(
              width: 24,
              height: 24,
              child: AppLoading(color: AppTokens.overlayIcon),
            ),
          )
        : AppIcon(AppIcons.camera01, color: AppTokens.overlayIcon);
    final Widget visual = banner
        ? ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: Container(
              height: 110,
              width: double.infinity,
              color: palette.accentSoft,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (provider != null)
                    Image(image: provider, fit: BoxFit.cover),
                  Container(color: palette.scrim.withValues(alpha: 0.35)),
                  overlay,
                ],
              ),
            ),
          )
        : Stack(
            alignment: Alignment.center,
            children: [
              FluentAvatar(avatar: url, name: name, size: 88),
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: palette.scrim.withValues(alpha: 0.35),
                ),
              ),
              overlay,
            ],
          );
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(onTap: busy ? null : onPick, child: visual),
    );
  }
}

class AndroidClanSettingsPage extends StatefulWidget {
  const AndroidClanSettingsPage({super.key, required this.clanId});

  final String clanId;

  @override
  State<AndroidClanSettingsPage> createState() =>
      _AndroidClanSettingsPageState();
}

class _AndroidClanSettingsPageState extends State<AndroidClanSettingsPage> {
  final _service = ClanService.instance;
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _motto = TextEditingController();
  String _emblem = '';
  bool _loading = true;
  Clan? _clan;
  String _iconUrl = '';
  String _bannerUrl = '';
  ClanPrivacy _privacy = ClanPrivacy.public;
  bool _autoAccept = false;
  bool _uploadingIcon = false;
  bool _uploadingBanner = false;
  bool _saving = false;
  String? _nameError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _service.getClan(widget.clanId).then((clan) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (clan == null) return;
        _clan = clan;
        _motto.text = clan.motto;
        _emblem = clan.emblem;
        _name.text = clan.name;
        _description.text = clan.description;
        _iconUrl = clan.iconUrl;
        _bannerUrl = clan.bannerUrl;
        _privacy = clan.privacy;
        _autoAccept = clan.autoAccept;
      });
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _motto.dispose();
    super.dispose();
  }

  Future<void> _pick({required bool banner}) async {
    if (_uploadingBanner || _uploadingIcon || _saving) return;
    final loc = AppLocalizations.of(context);
    setState(() => banner ? _uploadingBanner = true : _uploadingIcon = true);
    final url = await ClanImageField.pickAndUpload();
    if (!mounted) return;
    setState(() {
      _uploadingBanner = false;
      _uploadingIcon = false;
      if (url != null && url.isNotEmpty) {
        banner ? _bannerUrl = url : _iconUrl = url;
      }
    });
    if (url != null && url.isEmpty) {
      AppNotification.error(loc.clanErrImage);
    }
  }

  Future<void> _save() async {
    final loc = AppLocalizations.of(context);
    final clan = _clan;
    if (clan == null || _saving || _uploadingIcon || _uploadingBanner) return;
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
        iconUrl: _iconUrl != clan.iconUrl ? _iconUrl : null,
        bannerUrl: _bannerUrl != clan.bannerUrl ? _bannerUrl : null,
        privacy: _privacy != clan.privacy ? _privacy : null,
        autoAccept:
            _privacy == ClanPrivacy.public && _autoAccept != clan.autoAccept
            ? _autoAccept
            : null,
      );
      AppNotification.success(loc.clanSaved);
      if (mounted) Navigator.of(context).maybePop();
    } catch (err) {
      final reason = ClanService.reasonOf(err);
      if (reason.startsWith('name_') && mounted) {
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
    if (clan == null) return;
    final cfg = await _service.config();
    if (!mounted) return;
    final ok = await AppDialog.confirm(
      context,
      title: loc.clanDisband,
      body: loc.clanDisbandConfirm(cfg.disbandCooldownHours),
      confirmLabel: loc.clanDisband,
      danger: true,
    );
    if (!ok) return;
    setState(() => _saving = true);
    try {
      await _service.disband(clan.id);
      AppNotification.success(loc.clanDisbanded);
      if (mounted) Navigator.of(context).maybePop();
    } catch (err) {
      clanShowError(loc, err);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: palette.background,
      appBar: FluentAppBar(
        title: loc.clanSettings,
        actions: [
          if (_clan != null)
            _saving || _uploadingIcon || _uploadingBanner
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SizedBox(width: 20, height: 20, child: AppLoading()),
                  )
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _save,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        MaterialLocalizations.of(context).saveButtonLabel,
                        style: palette.typography.bodyStrong.copyWith(
                          color: palette.accent,
                        ),
                      ),
                    ),
                  ),
        ],
      ),
      body: _loading
          ? const Center(child: AppLoading())
          : _clan == null
          ? ClanRetry(
              onRetry: () {
                setState(() => _loading = true);
                _load();
              },
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: [
                FluentOverline(
                  loc.clanBanner,
                  padding: const EdgeInsets.only(bottom: 8),
                ),
                ClanImageField(
                  url: _bannerUrl,
                  label: loc.clanChangeBanner,
                  banner: true,
                  busy: _uploadingBanner,
                  onPick: () => _pick(banner: true),
                ),
                const SizedBox(height: AppSpacing.lg),
                Center(
                  child: ClanImageField(
                    url: _iconUrl,
                    name: _name.text,
                    label: loc.clanIcon,
                    busy: _uploadingIcon,
                    onPick: () => _pick(banner: false),
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                AppTextField(
                  controller: _name,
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
                  onPressed: _saving ? null : _disband,
                ),
              ],
            ),
    );
  }
}

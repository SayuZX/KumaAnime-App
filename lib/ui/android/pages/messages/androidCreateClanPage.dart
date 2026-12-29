import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/social/clanService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanSettingsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanWidgets.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';

class AndroidCreateClanPage extends StatefulWidget {
  const AndroidCreateClanPage({super.key});

  /// Resolves to the new clan id, or null when cancelled.
  static Future<String?> open(BuildContext context) =>
      NChatRoutes.push<String>(context, const AndroidCreateClanPage());

  @override
  State<AndroidCreateClanPage> createState() => _AndroidCreateClanPageState();
}

class _AndroidCreateClanPageState extends State<AndroidCreateClanPage> {
  final _service = ClanService.instance;
  final _name = TextEditingController();
  final _tag = TextEditingController();
  final _description = TextEditingController();
  final _motto = TextEditingController();
  String _emblem = 'sun';
  String _iconUrl = '';
  String _bannerUrl = '';
  ClanPrivacy _privacy = ClanPrivacy.public;
  bool _autoAccept = true;
  bool _uploadingIcon = false;
  bool _uploadingBanner = false;
  bool _saving = false;
  ClanConfig _config = ClanService.instance.cachedConfig;
  DateTime? _cooldown;
  String? _nameError;
  String? _tagError;
  bool _nameFree = false;
  bool _tagFree = false;
  Timer? _nameDebounce;
  Timer? _tagDebounce;
  StreamSubscription<int>? _wallet;
  int? _balance;
  bool _walletFailed = false;

  void _watchBalance() {
    _wallet?.cancel();
    _wallet = SocialService.instance.watchOrbBalance().listen((balance) {
      if (mounted) setState(() { _balance = balance; _walletFailed = false; });
    }, onError: (Object error) {
      if (mounted) setState(() { _balance = null; _walletFailed = true; });
    });
  }

  @override
  void initState() {
    super.initState();
    _watchBalance();
    _service.config(refresh: true).then((cfg) {
      if (mounted) setState(() => _config = cfg);
    });
    _service.createCooldownUntil().then((until) {
      if (mounted) setState(() => _cooldown = until);
    });
  }

  @override
  void dispose() {
    _nameDebounce?.cancel();
    _tagDebounce?.cancel();
    _wallet?.cancel();
    _name.dispose();
    _tag.dispose();
    _description.dispose();
    _motto.dispose();
    super.dispose();
  }

  void _onNameChanged(String value) {
    final loc = AppLocalizations.of(context);
    _nameDebounce?.cancel();
    final issue = value.trim().isEmpty ? null : ClanService.checkName(value);
    setState(() {
      _nameFree = false;
      _nameError = issue == null
          ? null
          : clanNameIssueText(loc, issue, tag: false);
    });
    if (issue != null || value.trim().isEmpty) return;
    _nameDebounce = Timer(const Duration(milliseconds: 450), () async {
      final free = await _service.nameAvailable(value);
      if (!mounted || _name.text != value) return;
      setState(() {
        _nameFree = free;
        _nameError = free ? null : loc.clanErrNameTaken;
      });
    });
  }

  void _onTagChanged(String value) {
    final loc = AppLocalizations.of(context);
    _tagDebounce?.cancel();
    final issue = value.trim().isEmpty ? null : ClanService.checkTag(value);
    setState(() {
      _tagFree = false;
      _tagError = issue == null
          ? null
          : clanNameIssueText(loc, issue, tag: true);
    });
    if (issue != null || value.trim().isEmpty) return;
    _tagDebounce = Timer(const Duration(milliseconds: 450), () async {
      final free = await _service.tagAvailable(value);
      if (!mounted || _tag.text != value) return;
      setState(() {
        _tagFree = free;
        _tagError = free ? null : loc.clanErrTagTaken;
      });
    });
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

  bool get _balanceOk => (_balance ?? 0) >= _config.createCost;

  bool get _canSubmit =>
      !_saving &&
      !_uploadingIcon &&
      !_uploadingBanner &&
      _cooldown == null &&
      _balanceOk &&
      _name.text.trim().isNotEmpty &&
      _tag.text.trim().isNotEmpty &&
      _nameError == null &&
      _tagError == null;

  Future<void> _create() async {
    final loc = AppLocalizations.of(context);
    final nameIssue = ClanService.checkName(_name.text);
    final tagIssue = ClanService.checkTag(_tag.text);
    if (nameIssue != null || tagIssue != null) {
      setState(() {
        _nameError = nameIssue == null
            ? null
            : clanNameIssueText(loc, nameIssue, tag: false);
        _tagError = tagIssue == null
            ? null
            : clanNameIssueText(loc, tagIssue, tag: true);
      });
      return;
    }
    setState(() => _saving = true);
    try {
      final clanId = await _service.create(
        name: _name.text,
        tag: _tag.text,
        privacy: _privacy,
        autoAccept: _privacy == ClanPrivacy.public && _autoAccept,
        description: _description.text,
        motto: _motto.text,
        emblem: _emblem,
        iconUrl: _iconUrl,
        bannerUrl: _bannerUrl,
      );
      AppNotification.success(loc.clanCreated);
      if (mounted) Navigator.of(context).pop(clanId);
    } catch (err) {
      final reason = ClanService.reasonOf(err);
      if (!mounted) return;
      if (reason.startsWith('name_')) {
        setState(() => _nameError = clanErrorText(loc, err));
      } else if (reason.startsWith('tag_')) {
        setState(() => _tagError = clanErrorText(loc, err));
      } else {
        if (reason == 'create_cooldown') {
          _service.createCooldownUntil().then((until) {
            if (mounted) setState(() => _cooldown = until);
          });
        }
        clanShowError(loc, err);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget? _availableMark(bool free) => free
      ? AppIcon(
          AppIcons.checkmarkCircle02,
          size: AppIconSize.inline,
          color: AppTokens.success,
        )
      : null;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final balance = _balance;
    return Scaffold(
      backgroundColor: palette.background,
      appBar: FluentAppBar(title: loc.ncCreateClan),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          if (_cooldown != null) ...[
            AppSurface(
              radius: AppRadius.md,
              color: palette.warningSoft,
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  AppIcon(
                    AppIcons.clock01,
                    size: AppIconSize.inline,
                    color: palette.warning,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      loc.clanCooldownCreate(
                        clanFormatDate(context, _cooldown!),
                      ),
                      style: palette.typography.body,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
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
            onChanged: _onNameChanged,
          ),
          if (_nameFree) _availableRow(loc),
          const SizedBox(height: AppSpacing.md),
          AppTextField(
            controller: _tag,
            label: loc.clanTag,
            hint: loc.clanTagHint,
            errorText: _tagError,
            maxLength: 5,
            onChanged: _onTagChanged,
          ),
          if (_tagFree) _availableRow(loc),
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
          const SizedBox(height: AppSpacing.xl),
          AppSurface(
            radius: AppRadius.lg,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Row(
              children: [
                AppIcon(
                  AppIcons.star,
                  size: AppIconSize.md,
                  color: palette.accent,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        loc.clanCreateCost(_config.createCost),
                        style: palette.typography.bodyStrong,
                      ),
                      const SizedBox(height: 2),
                      if (_walletFailed)
                        ClanRetry(onRetry: _watchBalance)
                      else if (balance == null)
                        const AppLoading(size: 18)
                      else
                        Text(
                          loc.clanOrbsBalance(balance),
                          style: palette.typography.caption.copyWith(
                            color: _balanceOk ? null : palette.danger,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton.primary(
            label: loc.clanCreateAction(_config.createCost),
            icon: AppIcons.add01,
            expand: true,
            loading: _saving,
            onPressed: _canSubmit ? _create : null,
          ),
        ],
      ),
    );
  }

  Widget _availableRow(AppLocalizations loc) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, top: 2),
      child: Row(
        children: [
          _availableMark(true)!,
          const SizedBox(width: AppSpacing.xs),
          Text(
            loc.clanAvailable,
            style: AppTypography.caption.copyWith(color: AppTokens.success),
          ),
        ],
      ),
    );
  }
}

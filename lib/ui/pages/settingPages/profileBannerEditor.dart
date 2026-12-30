import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/profile/repository.dart'
    show ProfileRepository, ProfileSession;
import 'package:kumaanime/features/profile/profile.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'profileImage.dart';

/// This sheet commits only the banner. Other editor fields remain private
/// until Save changes, even if a banner is applied while a field is invalid.
class ProfileBannerEditor extends StatefulWidget {
  const ProfileBannerEditor({
    super.key,
    required this.uid,
    required this.original,
    required this.draft,
  });

  final String uid;
  final UserProfile original, draft;

  @override
  State<ProfileBannerEditor> createState() => _ProfileBannerEditorState();
}

class _ProfileBannerEditorState extends State<ProfileBannerEditor> {
  final _social = SocialService.instance;
  late int _seed = widget.original.bannerSeed;
  late String _url = widget.original.banner;
  late ImageProvider? _image = fluentImageProvider(_url);
  ProfileImage? _file;
  bool _busy = false, _picking = false;
  bool _cancelled = false;
  double? _progress;
  String? _error;

  bool get _current => mounted && _social.uid == widget.uid && _social.isReady;
  bool get _changed =>
      _file != null ||
      _seed != widget.original.bannerSeed ||
      _url != widget.original.banner;

  @override
  void dispose() {
    _file?.cancelUpload();
    super.dispose();
  }

  void _preview(int seed, [ProfileImage? file]) {
    setState(() {
      _file = file;
      _url = '';
      _image = file == null ? null : MemoryImage(file.bytes);
      _seed = seed;
      _error = null;
    });
  }

  Future<void> _pick() async {
    final loc = AppLocalizations.of(context);
    setState(() => _busy = _picking = true);
    try {
      final file = await ProfileImage.pick(context, banner: true);
      if (_current && file != null) _preview(0, file);
    } on Exception catch (error) {
      if (mounted)
        _error = novaErrorText(loc, error, fallback: loc.epImageFailed);
    } finally {
      if (mounted) setState(() => _busy = _picking = false);
    }
  }

  Future<void> _apply() async {
    final loc = AppLocalizations.of(context);
    if (!_current) {
      setState(() => _error = loc.epChangesConflict);
      return;
    }
    setState(() {
      _busy = true;
      _cancelled = false;
      _error = null;
    });
    final original = widget.original;
    final previous = original.banner;
    final uid = widget.uid;
    final next = original.copy()..bannerSeed = _seed;
    try {
      final file = _file;
      if (_social.isOnline && file != null) {
        _progress = 0;
        next.banner = await file.upload(widget.uid, (value) {
          if (_current && !_cancelled) setState(() => _progress = value);
        });
        if (_cancelled) return;
        if (mounted) setState(() => _progress = null);
      } else {
        next.banner = file?.preview ?? _url;
      }
      if (!_current) {
        _error = loc.epChangesConflict;
        return;
      }
      final ok = await _social.saveUserProfile(
        next,
        original: original,
        onFailure: (failure) {
          _error = failure == ProfileSaveFailure.conflict
              ? loc.spStale
              : novaErrorText(loc, failure, fallback: loc.epSaveFailed);
        },
      );
      if (!ok) {
        _error ??= loc.epSaveFailed;
        return;
      }
      if (!_current) return;
      Navigator.pop(context, next);
      if (previous.isNotEmpty &&
          previous != next.banner &&
          previous != _social.avatar &&
          previous != widget.draft.avatar) {
        try {
          await ProfileImage.removeOwned(uid, previous, banner: true);
        } on Exception {
          if (_social.uid == uid)
            AppNotification.warning(loc.nsMediaChangeFailed);
        }
      }
    } on Exception catch (error) {
      if (!_cancelled) {
        _error = novaErrorText(
          loc,
          error,
          fallback: _progress == null ? loc.epSaveFailed : loc.msgUploadFailed,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _progress = null;
          _busy = false;
        });
      }
    }
  }

  late final _session = _social.memberUid != null
      ? ProfileRepository(widget.uid)
      : null;

  Widget _guard(Widget child) =>
      _session == null ? child : ProfileSession(repo: _session, child: child);

  Widget _art() => NovaBannerArt(
    image: _image,
    fallback: NovaBannerGenerator(
      uid: widget.uid,
      profile: widget.draft,
      seed: _seed,
    ),
  );

  void _expand() {
    final loc = AppLocalizations.of(context);
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => _guard(
          Scaffold(
            appBar: FluentAppBar(title: loc.previewBanner),
            body: SafeArea(
              child: InteractiveViewer(
                child: Center(
                  child: AspectRatio(aspectRatio: 3, child: _art()),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final resolved = NovaBannerGenerator.resolve(widget.uid, _seed);
    final caption = _image == null
        ? loc.bannerPalette(NovaBannerGenerator.palette(resolved))
        : loc.nsBannerPrivacy;
    return _guard(
      PopScope<UserProfile>(
        canPop: !_busy,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            AppPressable(
              semanticsLabel: loc.previewBanner,
              enabled: !_busy,
              onTap: _expand,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              child: AspectRatio(aspectRatio: 3, child: _art()),
            ),
            FluentTile(
              icon: AppIcons.view,
              title: loc.previewBanner,
              supporting: Semantics(
                liveRegion: true,
                child: Text(caption, style: colors.typography.caption),
              ),
              trailing: const AppIcon(AppIcons.arrowRight01),
              enabled: !_busy,
              onTap: _expand,
            ),
            FluentTileGroup(
              margin: EdgeInsets.zero,
              children: [
                FluentTile(
                  icon: AppIcons.sparkles,
                  title: loc.regenerateBanner,
                  enabled: !_busy,
                  onTap: () => _preview(
                    NovaBannerGenerator.regenerate(widget.uid, _seed),
                  ),
                ),
                FluentTile(
                  icon: AppIcons.image01,
                  title: loc.uploadCustomBanner,
                  enabled: !_busy,
                  onTap: _pick,
                ),
                FluentTile(
                  icon: AppIcons.rotate01,
                  title: loc.restoreDefaultBanner,
                  enabled:
                      !_busy &&
                      (_seed != 0 || _url.isNotEmpty || _file != null),
                  onTap: () => _preview(0),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (_progress case final value?) ...[
              FluentProgressBar(value: value),
              const SizedBox(height: AppSpacing.sm),
            ],
            if (_changed || _error != null) ...[
              Semantics(
                liveRegion: _error != null,
                child: Text(
                  _error ?? loc.applyBannerHint,
                  style: _error == null
                      ? colors.typography.bodySub
                      : colors.typography.body.copyWith(color: colors.danger),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            Row(
              children: [
                Expanded(
                  child: AppButton.subtle(
                    label: loc.ncCancel,
                    expand: true,
                    onPressed: !_busy
                        ? () => Navigator.pop(context)
                        : _progress == null || _cancelled
                        ? null
                        : () {
                            setState(() => _cancelled = true);
                            _file?.cancelUpload();
                          },
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: AppButton.primary(
                    label: loc.genresApply,
                    expand: true,
                    loading: _busy && !_picking,
                    onPressed: _busy || !_changed ? null : _apply,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

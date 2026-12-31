import 'package:kumaanime/core/messages/nchatPrefsService.dart';
import 'package:kumaanime/core/monetization/subscriptionAccess.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/profile/decoration_flags.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart' show NovaProfileMetrics;
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/profile_customization/models/customization_strings.dart';
import 'package:kumaanime/features/profile_customization/models/preview_motion.dart';
import 'package:kumaanime/features/profile_customization/widgets/decoration_preview.dart';
import 'package:kumaanime/features/profile_customization/widgets/member_identity.dart';
import 'package:kumaanime/features/profile_customization/widgets/preview_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationRoutes.dart';
import 'package:material_ui/material_ui.dart';

import '../../cosmetics/controllers/decoration_controller.dart';
import '../../cosmetics/widgets/nova_cosmetic_preview.dart';
import '../models/decoration_model.dart';
import '../models/decoration_product.dart';

class DecorationDetails extends StatefulWidget {
  const DecorationDetails({
    super.key,
    required this.item,
    required this.selection,
    this.imageUrl,
    this.name,
    this.profile,
    this.draftId,
  });
  final String? draftId, imageUrl, name;
  final DecorationProduct item;
  final UserProfile? profile;
  final String Function(DecorationSlot) selection;

  @override
  State<DecorationDetails> createState() => _DecorationDetailsState();
}

class _DecorationDetailsState extends State<DecorationDetails> {
  final _controller = DecorationController.instance;
  final _scroll = ScrollController();
  final _social = SocialService.instance;
  late final _changes = Listenable.merge([
    _controller,
    _controller.settings,
    _social.profileNotifier,
    ProfileDecorationFlags.avatar,
    ProfileDecorationFlags.effects,
    ProfileDecorationFlags.nameplates,
    NChatPrefsService.instance,
    SubscriptionAccess.instance.state,
  ]);
  int _replay = 0;
  bool _failed = false, _fullscreen = false;
  bool? _before;
  AvatarPreviewSurface _surface = AvatarPreviewSurface.profile;
  bool? _dark;
  MemberPlacement _placement = MemberPlacement.groupChat;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  String get _selected => widget.draftId ?? _controller.selected(widget.item.slot);

  void _play({
    bool? before,
    bool? fullscreen,
    bool? dark,
    AvatarPreviewSurface? surface,
  }) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _before = before ?? _before;
      _surface = surface ?? _surface;
      _fullscreen = fullscreen ?? _fullscreen;
      _dark = dark ?? _dark;
      _replay++;
    });
  }

  UserProfile get _profile {
    final profile = widget.profile;
    if (profile != null) return profile;
    final account = _social.profile;
    final name = widget.name?.trim() ?? '';
    final image = widget.imageUrl ?? account.avatar;
    final displayName = name.isNotEmpty ? name : account.resolvedName;
    if (image == account.avatar &&
        displayName.isNotEmpty &&
        displayName == account.resolvedName) {
      return account;
    }
    return account.copy()
      ..avatar = image
      ..displayName = displayName.isEmpty ? _social.nickname : displayName;
  }
  bool get _id => Localizations.localeOf(context).languageCode == 'id';

  Future<void> _save(String selected, {required bool remove}) async {
    final target = remove ? 'none' : widget.item.id;
    if (selected != _selected ||
        _controller.saving ||
        !_controller.canApply(target) ||
        (!remove &&
            (_before == true || _controller.productFor(widget.item.slot, target) == null))) {
      return;
    }
    if (widget.draftId != null) {
      Navigator.of(context).pop(target);
      return;
    }
    setState(() => _failed = false);
    try {
      await _controller.apply(target, slot: widget.item.slot);
    } on Exception {
      if (mounted) setState(() => _failed = true);
      return;
    }
    if (!mounted) return;
    AppNotification.success(
      remove
          ? (_id ? 'Dekorasi dilepas.' : 'Decoration removed.')
          : (_id ? 'Dekorasi diterapkan.' : 'Decoration applied.'),
    );
    Navigator.of(context).pop();
  }

  Future<void> _favorite() async {
    try {
      await _controller.toggleFavorite(widget.item.id);
    } on Exception {
      if (mounted)
        AppNotification.error(
          _id ? 'Favorit gagal disimpan.' : 'Could not save your favorites.',
        );
    }
  }

  Future<void> _subscribe() async {
    await MonetizationRoutes.open<void>(
      context,
      MonetizationRoutes.subscription,
    );
    if (mounted) await _controller.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final community = widget.item.slot == DecorationSlot.nameplate ||
        _surface == AvatarPreviewSurface.chat ||
        _surface == AvatarPreviewSurface.members;
    if (!community) return _details(context);
    return NChatAppearanceScope(
      themeContent: false,
      child: Builder(
        builder: (context) => _details(context, look: NChatLook.of(context)),
      ),
    );
  }

  Widget _details(BuildContext context, {NChatLook? look}) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final item = widget.item;
    final id = _id;
    return ListenableBuilder(
      listenable: _changes,
      builder: (context, _) {
        final profile = _profile;
        final state = _controller.status(item, draftId: widget.draftId);
        final prefs = _controller.preferences;
        final flags = NChatSettings.instance;
        final saving = _controller.saving;
        final plate = item.slot == DecorationSlot.nameplate;
        final avatar = item.slot == DecorationSlot.avatar;
        final placement = switch (_surface) {
          AvatarPreviewSurface.chat => MemberPlacement.groupChat,
          AvatarPreviewSurface.members => MemberPlacement.groupMembers,
          _ => plate ? _placement : null,
        };
        final chat = placement == MemberPlacement.groupChat ||
            placement == MemberPlacement.clanChat;
        final disabled = !prefs.enabled || flags.flag('disableDecorations');
        final reduceMotion = previewMotionDisabled(prefs) ||
            look?.animationIntensity == 0 ||
            (!plate && profile.profileEffect.reducedMotion);
        final hidePlate = chat && !flags.flag('showNameplatesInChat');
        final selected = _selected;
        final remove = state.equipped;
        // Opening an equipped product compares its removal, not a re-apply.
        final before = _before ?? remove;
        final target = remove ? 'none' : item.id;
        final showing = before ? selected : target;
        final available = _controller.productFor(item.slot, item.id) != null;
        final supported = (remove || available) && _controller.canApply(target);
        final dark = _dark ?? look?.colors.isDark ?? colors.isDark;
        String selection(DecorationSlot slot) => slot == item.slot ? showing : widget.selection(slot);
        bool canReplay(DecorationSlot slot) =>
            !reduceMotion &&
            canReplayPreview(
              context,
              profile.profileEffect,
              selection,
              slot: slot,
              inChat: chat,
            );
        final replay = canReplay(item.slot);
        final hint = switch (item.slot) {
          _ when disabled => loc.decorationsHidden,
          DecorationSlot.effect when flags.flag('disableProfileEffects') =>
            loc.decorationsHidden,
          DecorationSlot.effect when !replay && showing != 'none' => id
              ? 'Animasi efek profil dinonaktifkan.'
              : 'Profile effect animation is disabled.',
          DecorationSlot.avatar when chat && !prefs.showInChat => id
              ? 'Dekorasi avatar disembunyikan di chat.'
              : 'Avatar decorations are hidden in chat.',
          DecorationSlot.nameplate when hidePlate => loc.chatNameplatesHidden,
          _ => null,
        };
        final subscription =
            available &&
            state.locked &&
            state.premium &&
            SubscriptionAccess.instance.state.value.visible &&
            !_controller.loading &&
            _controller.error == null;
        final message = switch (_controller.error) {
          'sign_in_required' =>
            id
                ? 'Masuk untuk menerapkan dekorasi.'
                : 'Sign in to apply decorations.',
          'unavailable' =>
            id ? 'Akses belum bisa diperiksa.' : 'Could not check access.',
          _ when _failed =>
            id ? 'Gagal menyimpan. Coba lagi.' : 'Could not save. Try again.',
          _ when _controller.loading =>
            id ? 'Memeriksa akses…' : 'Checking access…',
          _ when !available => loc.plUnavailable,
          _ when state.locked => switch (state.kind) {
            'premium' =>
              id ? 'Khusus pelanggan Premium' : 'Premium subscribers only',
            'event' => id ? 'Eksklusif acara' : 'Event exclusive',
            'achievement' => id ? 'Perlu pencapaian' : 'Achievement required',
            _ => id ? 'Belum tersedia' : 'Not available',
          },
          _ => state.label.label(id),
        };
        final fullProfile = placement == null && _surface == AvatarPreviewSurface.profile;
        final effect = fullProfile ? selection(DecorationSlot.effect) : 'none';
        final framed = fullProfile && (item.slot == DecorationSlot.effect || effect.startsWith('effect_'));
        final Widget preview;
        if (placement != null) {
          preview = NameplatePreview(
            profile: profile,
            avatarId: selection(DecorationSlot.avatar),
            plateId: disabled || hidePlate ? 'none' : selection(DecorationSlot.nameplate),
            placement: placement,
            showPlacements: plate,
            onPlacement: (value) => setState(() => _placement = value),
            animate: plate ? replay : chat && canReplay(DecorationSlot.nameplate),
            replay: _replay,
            dark: dark,
          );
        } else if (fullProfile) {
          preview = DraftEffectViewport(
            effectId: effect,
            settings: profile.profileEffect,
            replay: _replay,
            complete: framed,
            child: DraftProfileHeader(
              profile: profile,
              selection: selection,
              replay: _replay,
            ),
          );
        } else {
          preview = DraftAvatarSizes(
            profile: profile,
            avatarId: selection(DecorationSlot.avatar),
            replay: _replay,
          );
        }
        final controls = PreviewControls(
          before: before,
          onCompare: (value) {
            if (value != before) _play(before: value);
          },
          dark: dark,
          onBrightness: () => _play(dark: !dark),
          onReplay: replay ? _play : null,
          fullscreen: _fullscreen,
          onFullscreen: () => _play(fullscreen: !_fullscreen),
        );
        final submit = subscription && !remove
            ? AppButton.primary(
                expand: true,
                label: id ? 'Lihat Premium' : 'View Premium',
                icon: AppIcons.diamond01,
                onPressed: saving ? null : _subscribe,
              )
            : AppButton(
                expand: true,
                variant: remove ? AppButtonVariant.danger : AppButtonVariant.primary,
                label: switch (item.slot) {
                  _ when !remove => loc.genresApply,
                  DecorationSlot.effect => loc.removeProfileEffect,
                  _ => loc.removeDecoration,
                },
                loading: saving,
                onPressed: !saving && supported && (remove || !before)
                    ? () => _save(selected, remove: remove)
                    : null,
              );
        final surface = PreviewPalette(
          dark: dark,
          child: Padding(
            padding: switch (_surface) {
              AvatarPreviewSurface.sizes => const EdgeInsets.symmetric(vertical: AppSpacing.lg),
              _ when fullProfile => EdgeInsets.zero,
              _ => AppSpacing.cardInsetsCompact,
            },
            child: reduceMotion
                ? MediaQuery(
                    data: MediaQuery.of(context).copyWith(disableAnimations: true),
                    child: preview,
                  )
                : preview,
          ),
        );
        final info = _PreviewInfo(
          item: item,
          state: state,
          message: message,
          failed: _failed,
          hint: hint,
          draft: widget.draftId != null,
          onRetry: _controller.error == 'unavailable' ? _controller.refresh : null,
          onRemove: !remove && selected != 'none' && !saving && _controller.canApply('none')
              ? () => _save(selected, remove: true)
              : null,
        );
        final viewport = LayoutBuilder(builder: (context, bounds) {
          final card = framed && !_fullscreen;
          final wide = card && bounds.maxWidth >= NovaResponsive.mediumWidth;
          Widget stage = surface;
          if (card) {
            final reserve = wide ? 0.0 : AppSpacing.touchTarget * 2;
            // Scale banner, avatar and border together. On short screens let
            // the whole card scroll instead of shrinking the text and targets.
            final width = ((bounds.maxHeight - reserve) * NovaProfileMetrics.effectAspect)
                .clamp(AppSpacing.touchTarget * 6, NovaResponsive.mediumWidth);
            stage = Center(
              heightFactor: 1,
              child: SizedBox(
                width: width,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  child: surface,
                ),
              ),
            );
          }
          return SingleChildScrollView(
            controller: _scroll,
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [Expanded(child: stage), Expanded(child: info)],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [stage, if (!_fullscreen) info],
                  ),
          );
        });
        return PopScope<String>(
          canPop: !saving && !_fullscreen,
          onPopInvokedWithResult: (popped, _) {
            if (!popped && _fullscreen) _play(fullscreen: false);
          },
          child: Scaffold(
            backgroundColor: _fullscreen
                ? (dark ? AppColors.dark : AppColors.light).background
                : colors.background,
            appBar: _fullscreen ? null : FluentAppBar(
              title: item.title,
              actions: [
                AppIconButton(
                  icon: NovaIcons.favorite,
                  isSelected: state.favorite,
                  color: state.favorite ? colors.peach : colors.text,
                  tooltip: state.favorite
                      ? (id ? 'Hapus dari favorit' : 'Remove from favorites')
                      : (id ? 'Tambah ke favorit' : 'Add to favorites'),
                  onPressed: saving ? null : _favorite,
                ),
              ],
            ),
            body: SafeArea(
              top: _fullscreen && !fullProfile,
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: _fullscreen && fullProfile
                      ? NovaProfileMetrics.contentWidth : NovaResponsive.mediumWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!_fullscreen) controls,
                      if (avatar && !_fullscreen)
                        NovaTabBar<AvatarPreviewSurface>(
                          values: AvatarPreviewSurface.values,
                          selected: _surface,
                          labelOf: (surface) => surface.label(loc),
                          onChanged: (surface) {
                            if (surface != _surface) _play(surface: surface);
                          },
                        ),
                      Expanded(key: const ValueKey('preview'), child: viewport),
                      if (_fullscreen)
                        PreviewPalette(dark: dark, child: controls)
                      else
                        PreviewActions(
                          onCancel: saving ? null : () => Navigator.of(context).pop(),
                          submit: submit,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PreviewInfo extends StatelessWidget {
  const _PreviewInfo({
    required this.item,
    required this.state,
    required this.message,
    required this.failed,
    required this.hint,
    required this.draft,
    required this.onRetry,
    required this.onRemove,
  });

  final DecorationProduct item;
  final DecorationStatus state;
  final String message;
  final bool failed, draft;
  final String? hint;
  final VoidCallback? onRetry, onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final description = item.copy(loc.localeName == 'id');
    final icon = switch (state.label) {
      DecorationFilter.free => AppIcons.gift,
      DecorationFilter.equipped || DecorationFilter.owned => AppIcons.checkmarkCircle02,
      _ => AppIcons.squareLock02,
    };
    return Padding(
      padding: AppSpacing.cardInsets,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.sm,
        children: [
          if (description.isNotEmpty)
            Text(description, style: colors.typography.body),
          Row(
            spacing: AppSpacing.sm,
            children: [
              AppIcon(icon, size: AppIconSize.sm, color: colors.textSub),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: colors.typography.bodySub.copyWith(
                      color: failed ? colors.danger : colors.textSub,
                    ),
                  ),
                ),
              ),
              if (onRetry != null)
                AppButton.text(label: loc.retry, onPressed: onRetry),
            ],
          ),
          if (hint case final text?) Text(text, style: colors.typography.bodySub),
          if (draft) Text(loc.decorationDraftHint, style: colors.typography.bodySub),
          if (onRemove != null)
            AppButton.subtleDanger(
              icon: AppIcons.delete02,
              label: item.slot == DecorationSlot.effect
                  ? loc.removeProfileEffect
                  : loc.removeDecoration,
              onPressed: onRemove,
            ),
        ],
      ),
    );
  }
}

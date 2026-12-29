import 'package:kumaanime/core/monetization/subscriptionAccess.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationRoutes.dart';
import 'package:material_ui/material_ui.dart';

import '../../cosmetics/controllers/decoration_controller.dart';
import '../models/decoration_model.dart';
import '../models/decoration_product.dart';
import '../../cosmetics/widgets/nova_cosmetic_preview.dart';

class DecorationDetails extends StatefulWidget {
  const DecorationDetails({
    super.key,
    required this.item,
    required this.imageUrl,
    required this.name,
    this.draftId,
  });
  final String? draftId;
  final DecorationProduct item;
  final String imageUrl, name;

  @override
  State<DecorationDetails> createState() => _DecorationDetailsState();
}

class _DecorationDetailsState extends State<DecorationDetails> {
  final _controller = DecorationController.instance;
  int _replay = 0;
  bool _failed = false;
  bool _compare = false;
  bool get _id => Localizations.localeOf(context).languageCode == 'id';

  Future<void> _save(bool remove) async {
    final target = remove ? 'none' : widget.item.id;
    if (_controller.saving || !_controller.canApply(target)) return;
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
    final colors = context.appColors;
    final item = widget.item;
    final profile = item.slot == DecorationSlot.effect;
    final id = _id;
    return ListenableBuilder(
      listenable: Listenable.merge([
        _controller,
        SubscriptionAccess.instance.state,
      ]),
      builder: (context, _) {
        final state = _controller.status(item, draftId: widget.draftId);
        final prefs = _controller.preferences;
        final reduce =
            prefs.batterySaver ||
            prefs.reduceMotion ||
            AppAnimations.disabled(context) ||
            (profile &&
                SocialService.instance.profile.profileEffect.reducedMotion);
        final saving = _controller.saving;
        final plate = item.slot == DecorationSlot.nameplate;
        final selected = widget.draftId ?? _controller.selected(item.slot);
        final remove = state.equipped;
        final comparing = plate && _compare && !remove;
        final supported = _controller.canApply(remove ? 'none' : item.id);
        final subscription =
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
          _ when state.locked => switch (state.kind) {
            'premium' =>
              id ? 'Khusus pelanggan Premium' : 'Premium subscribers only',
            'event' => id ? 'Eksklusif acara' : 'Event exclusive',
            'achievement' => id ? 'Perlu pencapaian' : 'Achievement required',
            _ => id ? 'Belum tersedia' : 'Not available',
          },
          _ => state.label.label(id),
        };
        return PopScope(
          canPop: !saving,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (plate)
                NameplatePreview(
                  plateId: comparing ? selected : item.id,
                  name: widget.name,
                  imageUrl: widget.imageUrl,
                  animate: !reduce && !comparing,
                  replay: _replay,
                )
              else
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: SizedBox(
                    height: profile
                        ? (MediaQuery.sizeOf(context).height * .54).clamp(
                            150.0,
                            520.0,
                          )
                        : (MediaQuery.sizeOf(context).height * .28).clamp(
                            150.0,
                            330.0,
                          ),
                    child: NovaCosmeticPreview(
                      item: item,
                      imageUrl: widget.imageUrl,
                      name: widget.name,
                      live: true,
                      animated: !reduce,
                      replay: _replay,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(item.title, style: colors.typography.title),
                  ),
                  if (!reduce)
                    AppIconButton(
                      icon: AppIcons.videoReplay,
                      tooltip: AppLocalizations.of(context).epReplayPreview,
                      onPressed: () => setState(() {
                        _compare = false;
                        _replay++;
                      }),
                    ),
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
              Text(item.copy(id), style: colors.typography.body),
              const SizedBox(height: 10),
              Row(
                children: [
                  AppIcon(
                    state.locked
                        ? AppIcons.squareLock02
                        : state.free
                        ? AppIcons.gift
                        : AppIcons.checkmarkCircle02,
                    size: 16,
                    color: colors.textSub,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        message,
                        style: colors.typography.bodySub.copyWith(
                          color: _failed ? colors.danger : colors.textSub,
                        ),
                      ),
                    ),
                  ),
                  if (_controller.error == 'unavailable')
                    AppButton.text(
                      label: id ? 'Coba lagi' : 'Retry',
                      onPressed: _controller.refresh,
                    ),
                ],
              ),
              const SizedBox(height: 20),
              OverflowBar(
                spacing: 10,
                overflowSpacing: 4,
                alignment: MainAxisAlignment.end,
                children: [
                  AppButton.text(
                    label: id ? 'Batal' : 'Cancel',
                    onPressed: saving
                        ? null
                        : () => Navigator.of(context).pop(),
                  ),
                  if (plate && !remove)
                    AppButton.text(
                      label: comparing
                          ? (id ? 'Pratinjau' : 'Preview')
                          : (id ? 'Atur ulang' : 'Reset'),
                      onPressed: saving
                          ? null
                          : () => setState(() => _compare = !comparing),
                    ),
                  if (plate && !remove && selected != 'none')
                    AppButton.danger(
                      label: id ? 'Lepas' : 'Remove',
                      onPressed: !saving && _controller.canApply('none')
                          ? () => _save(true)
                          : null,
                    ),
                  if (subscription && !remove)
                    AppButton.primary(
                      label: id ? 'Lihat Premium' : 'View Premium',
                      icon: AppIcons.diamond01,
                      onPressed: _subscribe,
                    )
                  else if (remove)
                    AppButton.danger(
                      label: id ? 'Lepas' : 'Remove',
                      loading: saving,
                      onPressed: supported ? () => _save(true) : null,
                    )
                  else
                    AppButton.primary(
                      label: id ? 'Terapkan' : 'Apply',
                      loading: saving,
                      onPressed: supported && !comparing
                          ? () => _save(false)
                          : null,
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

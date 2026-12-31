part of 'immersive.dart';

Future<void> openNovaProfileImage(
  BuildContext context,
  ImageProvider image,
  Object tag,
  String label, {
  required bool motion,
}) {
  final animate = motion && !NovaProfileMetrics.reduced(context);
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      transitionDuration: animate ? AppAnimations.page : Duration.zero,
      reverseTransitionDuration: animate
          ? AppAnimations.pageReverse
          : Duration.zero,
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (context, _, _) {
        final preview = Image(
          image: ResizeImage(
            image,
            width: 2560,
            height: 2560,
            policy: ResizeImagePolicy.fit,
          ),
          fit: BoxFit.contain,
          semanticLabel: label,
          errorBuilder: (_, _, _) => Text(
            AppLocalizations.of(context).epImageFailed,
            textAlign: TextAlign.center,
            style: context.appColors.typography.body.copyWith(
              color: AppTokens.overlayIcon,
            ),
          ),
        );
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light.copyWith(
            statusBarColor: Colors.transparent,
          ),
          child: Scaffold(
            backgroundColor: Colors.black,
            body: Stack(
              fit: StackFit.expand,
              children: [
                InteractiveViewer(
                  maxScale: 5,
                  child: Center(
                    child: animate ? Hero(tag: tag, child: preview) : preview,
                  ),
                ),
                SafeArea(
                  child: Align(
                    alignment: AlignmentDirectional.topStart,
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      child: AppIconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        icon: AppIcons.cancel01,
                        color: AppTokens.overlayIcon,
                        backgroundColor: context.appColors.scrim,
                        onPressed: () => Navigator.pop(context),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Both the editor and the published space use the same image bounds and crop.
class NovaSpaceIdentity extends StatefulWidget {
  const NovaSpaceIdentity({
    super.key,
    required this.name,
    required this.avatar,
    required this.banner,
    required this.accent,
    this.child = const SizedBox.shrink(),
    this.motion = true,
    this.onEditBanner,
    this.onEditAvatar,
    this.avatarHeroTag,
  });

  final String name, avatar, banner;
  final Color accent;
  final Widget child;
  final bool motion;
  final VoidCallback? onEditBanner, onEditAvatar;
  final Object? avatarHeroTag;

  @override
  State<NovaSpaceIdentity> createState() => _NovaSpaceIdentityState();
}

class _NovaSpaceIdentityState extends State<NovaSpaceIdentity> {
  final _bannerTag = Object(), _avatarTag = Object();
  late ImageProvider? _cover = fluentImageProvider(widget.banner);

  @override
  void didUpdateWidget(NovaSpaceIdentity oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.banner != widget.banner)
      _cover = fluentImageProvider(widget.banner);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final motion = widget.motion && !NovaProfileMetrics.reduced(context);
    final avatarTag = widget.avatarHeroTag ?? _avatarTag;
    final image = _cover;
    final edit = widget.onEditBanner;
    final editAvatar = widget.onEditAvatar;
    final photo = widget.avatar.trim();
    final viewPhoto = photo.startsWith('https://') || photo.startsWith('data:');
    return LayoutBuilder(
      builder: (context, box) {
        final face = AvatarPhoto(
          imageUrl: photo,
          name: widget.name,
          size: NovaProfileMetrics.diameter(box.maxWidth),
          account: false,
        );
        return NovaProfileHeader(
          centered: true,
          banner: NovaProfileBanner(
            image: image,
            fallback: NovaBannerGenerator.space(accent: widget.accent),
            label: edit != null && image == null
                ? loc.clanChangeBanner
                : loc.clanBanner,
            accent: widget.accent,
            tint: colors.tint(widget.accent),
            heroTag: _bannerTag,
            motion: motion,
            onTap: image == null
                ? edit
                : () => openNovaProfileImage(
                    context,
                    image,
                    _bannerTag,
                    loc.clanBanner,
                    motion: motion,
                  ),
          ),
          coverAction: edit == null
              ? null
              : NovaProfileAction(
                  child: AppIconButton(
                    icon: AppIcons.image01,
                    tooltip: loc.clanChangeBanner,
                    onPressed: edit,
                  ),
                ),
          avatar: NovaAvatarOverlay(
            label: editAvatar == null ? widget.name : loc.ncSetNewPhoto,
            motion: motion,
            bordered: true,
            onTap:
                editAvatar ??
                (!viewPhoto
                    ? null
                    : () {
                        final provider = fluentImageProvider(photo);
                        if (provider != null)
                          openNovaProfileImage(
                            context,
                            provider,
                            avatarTag,
                            widget.name,
                            motion: motion,
                          );
                      }),
            child: Stack(
              children: [
                motion ? Hero(tag: avatarTag, child: face) : face,
                if (editAvatar != null)
                  PositionedDirectional(
                    bottom: 0,
                    end: 0,
                    child: CircleAvatar(
                      radius: AppSpacing.lg,
                      backgroundColor: colors.layer,
                      child: AppIcon(
                        AppIcons.camera01,
                        size: AppIconSize.sm,
                        color: colors.text,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          child: widget.child,
        );
      },
    );
  }
}

class NovaSpaceHeading extends StatelessWidget {
  const NovaSpaceHeading({
    super.key,
    required this.name,
    required this.summary,
    required this.memberCount,
    this.online,
    this.prefix,
    this.suffix,
  });

  final String name, summary;
  final int memberCount;
  final ValueListenable<int?>? online;
  final Widget? prefix, suffix;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final presence = online;
    final loc = AppLocalizations.of(context);
    final members = Text(
      summary,
      textAlign: TextAlign.center,
      style: colors.typography.bodySub,
    );
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: AppSpacing.xs,
          children: [
            ?prefix,
            Flexible(
              child: Text(
                name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: colors.typography.title,
              ),
            ),
            ?suffix,
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        if (presence == null)
          members
        else
          ValueListenableBuilder<int?>(
            valueListenable: presence,
            child: members,
            builder: (context, count, child) => Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                child!,
                if (count != null && count > 0 && count <= memberCount)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: AppSpacing.itemTight / 2,
                        backgroundColor: colors.success,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text(
                          loc.ncOnlineCount(
                            NumberFormat.decimalPattern(loc.localeName)
                                .format(count),
                          ),
                          style: colors.typography.bodySub,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

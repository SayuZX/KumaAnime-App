import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/policies/policies.dart';
import 'package:kumaanime/features/settings/sections/language.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class NChatRegistrationHeader extends StatelessWidget {
  const NChatRegistrationHeader({
    super.key,
    required this.title,
    required this.description,
  });
  final String title, description;

  @override
  Widget build(BuildContext context) {
    final type = context.appColors.typography;
    final compact =
        MediaQuery.sizeOf(context).width < 360 &&
        MediaQuery.textScalerOf(context).scale(20) > 26;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: compact ? type.title : type.display),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          description,
          style: type.bodySub.copyWith(
            fontSize: type.body.fontSize,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}

class NChatRegistrationProgress extends StatelessWidget {
  const NChatRegistrationProgress({super.key, required this.step});
  final int step;

  @override
  Widget build(BuildContext context) {
    final value = step / 8;
    return Semantics(
      label: AppLocalizations.of(context).reqProgress,
      value: '$step / 8',
      child: ExcludeSemantics(child: FluentProgressBar(value: value)),
    );
  }
}

class NChatRegistrationButton extends StatelessWidget {
  const NChatRegistrationButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    duration: AppAnimations.disabled(context)
        ? Duration.zero
        : AppAnimations.fast,
    opacity: onPressed == null && !loading ? .72 : 1,
    child: AppButton.primary(
      label: label,
      height: AppSpacing.touchTarget + AppSpacing.xs,
      expand: true,
      loading: loading,
      onPressed: onPressed,
    ),
  );
}

class NChatRegistrationError extends StatelessWidget {
  const NChatRegistrationError(this.message, {super.key});
  final String? message;

  @override
  Widget build(BuildContext context) => message == null
      ? const SizedBox.shrink()
      : Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: Text(
              message!,
              style: context.appColors.typography.body.copyWith(
                color: context.appColors.danger,
              ),
            ),
          ),
        );
}

ThemeData novaAuthenticationTheme(BuildContext context) {
  final theme = Theme.of(context);
  final border = OutlineInputBorder(
    borderSide: BorderSide.none,
    borderRadius: BorderRadius.circular(AppRadius.md),
  );
  return theme.copyWith(
    inputDecorationTheme: theme.inputDecorationTheme.copyWith(
      border: border,
      enabledBorder: border,
      disabledBorder: border,
    ),
  );
}

/// A scrollable step with a reachable bottom action when there is space. When
/// the keyboard opens, both content and actions stay in the same scroll view.
class NChatRegistrationStep extends StatelessWidget {
  const NChatRegistrationStep({super.key, required this.child, this.actions});
  final Widget child;
  final Widget? actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              child,
              if (actions != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xxxl),
                  child: actions,
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class NChatOnboardingScaffold extends StatefulWidget {
  const NChatOnboardingScaffold({
    super.key,
    required this.step,
    required this.child,
    this.onBack,
    this.trailing,
    this.heroTag,
  });
  final int step;
  final Widget child;
  final VoidCallback? onBack;
  final Widget? trailing;
  final Object? heroTag;

  @override
  State<NChatOnboardingScaffold> createState() =>
      _NChatOnboardingScaffoldState();
}

class _NChatOnboardingScaffoldState extends State<NChatOnboardingScaffold> {
  double _drag = 0;
  bool _backward = false;

  @override
  void didUpdateWidget(NChatOnboardingScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.step != oldWidget.step) _backward = widget.step < oldWidget.step;
  }

  static Widget _transition(Widget child, Animation<double> animation) =>
      AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) {
          final entering = animation.status != AnimationStatus.reverse;
          final value = entering
              ? const Interval(
                  .18,
                  1,
                  curve: AppAnimations.enter,
                ).transform(animation.value)
              : animation.value;
          final direction = Directionality.of(context) == TextDirection.rtl
              ? -1.0
              : 1.0;
          final back =
              context
                  .findAncestorStateOfType<_NChatOnboardingScaffoldState>()
                  ?._backward ==
              true;
          return IgnorePointer(
            ignoring: !entering,
            child: ExcludeSemantics(
              excluding: !entering,
              child: Opacity(
                opacity: value.clamp(0.0, 1.0),
                child: FractionalTranslation(
                  translation: Offset(
                    direction * (entering == back ? -1 : 1) * .12 * (1 - value),
                    0,
                  ),
                  child: child,
                ),
              ),
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final disabled = AppAnimations.disabled(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final formTheme = novaAuthenticationTheme(context);
    final header = Row(
      children: [
        if (widget.onBack != null)
          AppIconButton(
            icon: rtl ? AppIcons.arrowRight01 : AppIcons.arrowLeft01,
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: widget.onBack,
          ),
        if (widget.step > 1 && widget.heroTag != null) ...[
          NChatMark(tag: widget.heroTag, size: 32),
          const SizedBox(width: AppSpacing.md),
        ],
        Expanded(
          child: widget.step == 1
              ? const SizedBox.shrink()
              : NChatRegistrationProgress(step: widget.step),
        ),
        if (widget.trailing != null) widget.trailing!,
      ],
    );
    return Theme(
      data: formTheme,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Stack(
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: MediaQuery.sizeOf(context).width < 360
                          ? AppSpacing.lg
                          : AppSpacing.xxxl,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (widget.step > 1 ||
                            widget.onBack != null ||
                            widget.trailing != null)
                          SizedBox(
                            height: AppSpacing.touchTarget,
                            child: header,
                          ),
                        Expanded(
                          child: Transform.translate(
                            offset: Offset(_drag * (rtl ? -1 : 1), 0),
                            child: disabled
                                ? widget.child
                                : AnimatedSwitcher(
                                    duration: AppAnimations.page,
                                    reverseDuration: AppAnimations.fast,
                                    transitionBuilder: _transition,
                                    child: widget.child,
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.onBack != null)
                    PositionedDirectional(
                      start: 0,
                      top: AppSpacing.touchTarget,
                      bottom: 0,
                      width: AppSpacing.lg,
                      child: GestureDetector(
                        excludeFromSemantics: true,
                        behavior: HitTestBehavior.translucent,
                        onHorizontalDragUpdate: (d) => setState(() {
                          _drag = (_drag + d.delta.dx * (rtl ? -1 : 1)).clamp(
                            0.0,
                            180.0,
                          );
                        }),
                        onHorizontalDragCancel: () => setState(() => _drag = 0),
                        onHorizontalDragEnd: (d) {
                          final back =
                              _drag >= 72 ||
                              d.velocity.pixelsPerSecond.dx * (rtl ? -1 : 1) >
                                  500;
                          setState(() => _drag = 0);
                          if (back) widget.onBack?.call();
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NChatMark extends StatelessWidget {
  const NChatMark({super.key, this.tag, this.size = 88});
  final Object? tag;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final mark = SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          NovaMark(size: size),
          PositionedDirectional(
            bottom: 0,
            end: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.accent,
                shape: BoxShape.circle,
                border: Border.all(color: colors.background, width: 2),
              ),
              child: Padding(
                padding: EdgeInsets.all(size * .08),
                child: AppIcon(
                  AppIcons.message02,
                  size: size * .28,
                  color: colors.onAccent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return ExcludeSemantics(
      child: tag == null || AppAnimations.disabled(context)
          ? mark
          : Hero(tag: tag!, transitionOnUserGestures: true, child: mark),
    );
  }
}

class NChatWelcome extends StatelessWidget {
  const NChatWelcome({
    super.key,
    required this.onStart,
    this.onLogin,
    this.onBack,
    this.accountName,
    this.acceptance,
    this.loading = false,
    this.heroTag,
    this.extra,
  });
  final VoidCallback? onStart;
  final Widget? acceptance;
  final bool loading;
  final VoidCallback? onLogin, onBack;
  final String? accountName;
  final Object? heroTag;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final canChooseLanguage = context.read<AppProvider?>() != null;
    final size = MediaQuery.sizeOf(context);
    final compact =
        size.height < 700 ||
        (size.width < 420 && MediaQuery.textScalerOf(context).scale(20) > 26);
    return NChatOnboardingScaffold(
      step: 1,
      onBack: onBack,
      trailing: canChooseLanguage
          ? AppIconButton(
              icon: AppIcons.languageCircle,
              tooltip: loc.selectLanguage,
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => const LanguageSettings(embedded: false),
                ),
              ),
            )
          : null,
      child: NChatRegistrationStep(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!compact) const SizedBox(height: AppSpacing.largeGap),
            AppEntrance(
              child: NChatMark(tag: heroTag, size: compact ? 60 : 88),
            ),
            SizedBox(height: compact ? AppSpacing.lg : AppSpacing.xxxl),
            NChatRegistrationHeader(
              title: loc.ncWelcomeTitle,
              description: accountName == null
                  ? loc.ncWelcomeBody
                  : loc.nrReuse,
            ),
          ],
        ),
        actions: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                TextButton(
                  onPressed: () => openNovaPolicy(context, 'terms'),
                  child: Text(loc.aiTerms),
                ),
                TextButton(
                  onPressed: () => openNovaPolicy(context, 'privacy'),
                  child: Text(loc.aiPrivacy),
                ),
                if (acceptance != null)
                  TextButton(
                    onPressed: () => openNovaPolicy(context, 'messages'),
                    child: Text(loc.chatpTitle),
                  ),
              ],
            ),
            if (acceptance != null) acceptance!,
            const SizedBox(height: AppSpacing.sm),
            NChatRegistrationButton(
              label: accountName == null
                  ? loc.nchatGetStarted
                  : loc.nrWelcomeBack(accountName!),
              loading: loading,
              onPressed: onStart == null || loading
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      onStart!();
                    },
            ),
            if (onLogin != null)
              TextButton(onPressed: onLogin, child: Text(loc.nrExisting)),
            if (extra != null) extra!,
          ],
        ),
      ),
    );
  }
}

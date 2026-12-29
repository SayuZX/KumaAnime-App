import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';
import 'package:kumaanime/core/design_system/cards/nova_card.dart';

abstract final class AppTheme {
  static ThemeData build(AppColors colors, {String? fontFamily}) {
    final scheme = colors.scheme;
    final font = fontFamily ?? currentUserSettings?.fontFamily ?? 'NotoSans';
    final type = colors.typography.material.apply(fontFamily: font);
    const controlSize = Size.square(AppSpacing.touchTarget);
    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.lg),
    );
    final input = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(color: colors.strokeStrong),
    );
    final focus = input.copyWith(
      borderSide: BorderSide(color: colors.accent, width: 2),
    );
    final error = input.copyWith(
      borderSide: BorderSide(color: colors.danger, width: 1.5),
    );
    final reduced = AppAnimations.reduce;
    final data = ThemeData(
      useMaterial3: true,
      applyElevationOverlayColor: false,
      colorScheme: scheme,
      extensions: [colors, const NovaCardStyle()],
      fontFamily: font,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      scaffoldBackgroundColor: colors.background,
      canvasColor: colors.background,
      cardColor: colors.layer,
      dividerColor: colors.stroke,
      focusColor: colors.accent.withValues(alpha: .16),
      hoverColor: colors.text.withValues(alpha: .06),
      highlightColor: colors.text.withValues(alpha: .08),
      splashColor: colors.accent.withValues(alpha: .12),
      iconTheme: IconThemeData(size: AppIconSize.md, color: colors.text),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: controlSize,
          iconSize: AppIconSize.md,
          padding: const EdgeInsets.all(AppSpacing.sm),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      appBarTheme: AppBarThemeData(
        backgroundColor: colors.background,
        foregroundColor: colors.text,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: type.titleLarge,
        scrolledUnderElevation: 0,
        elevation: 0,
      ),
      dividerTheme: DividerThemeData(
        color: colors.stroke,
        thickness: 1,
        space: 1,
      ),
      cardTheme: CardThemeData(
        color: colors.layer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: controlShape,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.sheet,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        barrierColor: colors.scrim,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          side: BorderSide(color: colors.stroke),
        ),
        titleTextStyle: type.titleLarge,
        contentTextStyle: type.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.sheet,
        modalBackgroundColor: colors.sheet,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: colors.scrim,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.xl),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.sheet,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: colors.stroke),
        ),
        textStyle: type.bodyLarge,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: colors.accent,
        inactiveTrackColor: colors.stroke,
        thumbColor: colors.accent,
        overlayColor: colors.accent.withValues(alpha: 0.16),
        trackHeight: 4,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        fillColor: colors.layer,
        hintStyle: type.bodyMedium,
        labelStyle: type.bodyMedium,
        errorStyle: type.bodySmall?.copyWith(color: colors.danger),
        border: input,
        focusedBorder: focus,
        errorBorder: error,
        focusedErrorBorder: error,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colors.accent,
        selectionColor: colors.accent.withValues(alpha: .28),
        selectionHandleColor: colors.accent,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: controlSize,
          shape: controlShape,
          textStyle: type.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: controlSize,
          textStyle: type.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: controlSize,
          shape: controlShape,
          textStyle: type.labelLarge,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: controlSize,
          shape: controlShape,
          textStyle: type.labelLarge,
          backgroundColor: colors.sheet,
          surfaceTintColor: Colors.transparent,
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.text,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        textStyle: type.bodySmall?.copyWith(color: colors.background),
      ),
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          for (final platform in TargetPlatform.values)
            platform: switch (platform) {
              TargetPlatform.android when !reduced =>
                const PredictiveBackPageTransitionsBuilder(),
              TargetPlatform.iOS when !reduced =>
                const CupertinoPageTransitionsBuilder(),
              _ => const CinemaTransition(),
            },
        },
      ),
    );
    return data.copyWith(
      textTheme: data.textTheme
          .merge(type)
          .copyWith(bodyMedium: type.bodyMedium?.copyWith(color: colors.text)),
    );
  }
}

class CinemaTransition extends PageTransitionsBuilder {
  const CinemaTransition();
  @override
  Duration get transitionDuration => AppAnimations.page;
  @override
  Duration get reverseTransitionDuration => AppAnimations.pageReverse;
  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => cinemaEntry(context, animation, child);
}

Widget cinemaEntry(
  BuildContext context,
  Animation<double> animation,
  Widget child,
) {
  if (MediaQuery.disableAnimationsOf(context) || AppAnimations.reduce)
    return child;
  final curve = animation.drive(CurveTween(curve: AppAnimations.enter));
  return FadeTransition(
    opacity: curve,
    child: SlideTransition(
      position: curve.drive(
        Tween(begin: const Offset(0, 0.035), end: Offset.zero),
      ),
      child: child,
    ),
  );
}

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/animations/animations.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/features/player/models/player_models.dart';

/// Shared dark cinematic bottom-sheet frame for Nova Player selectors.
class NovaPlayerSheetFrame extends StatelessWidget {
  const NovaPlayerSheetFrame({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    String? subtitle,
    Widget? trailing,
    required Widget child,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      builder: (_) => NovaPlayerSheetFrame(
        title: title,
        subtitle: subtitle,
        trailing: trailing,
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
          maxWidth: 520,
        ),
        decoration: BoxDecoration(
          color: AppTokens.sheet,
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(color: AppTokens.strokeStrong),
          boxShadow: AppTokens.shadow(2),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: AppTokens.textSub.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(title, style: AppTypography.subtitle),
                        if (subtitle != null && subtitle!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              subtitle!,
                              style: AppTypography.caption,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
            ),
            Divider(height: 1, color: AppTokens.stroke),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(14, 10, 14, 14 + bottomInset),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Quality selector sheet.
class NovaQualitySheet extends StatelessWidget {
  const NovaQualitySheet({
    super.key,
    required this.options,
    required this.onSelected,
  });

  final List<NovaQualityOption> options;
  final ValueChanged<NovaQualityOption> onSelected;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text('Auto quality active', style: AppTypography.bodySub),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final opt in options)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _SheetOptionRow(
              title: opt.label,
              subtitle: opt.bitrate != null && opt.bitrate! > 0
                  ? '${(opt.bitrate! / 1000).round()} kbps'
                  : (opt.isAuto ? 'Adapts to connection' : null),
              selected: opt.isSelected,
              onTap: () {
                Navigator.of(context).pop();
                onSelected(opt);
              },
            ),
          ),
      ],
    );
  }
}

/// Playback speed selector sheet.
class NovaSpeedSheet extends StatelessWidget {
  const NovaSpeedSheet({
    super.key,
    required this.speeds,
    required this.currentSpeed,
    required this.onSelected,
  });

  final List<double> speeds;
  final double currentSpeed;
  final ValueChanged<double> onSelected;

  String _format(double v) =>
      v == v.roundToDouble() ? '${v.toStringAsFixed(0)}.0x' : '${v}x';

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final speed in speeds)
          _SpeedChip(
            label: speed == 1.0 ? 'Normal (1x)' : _format(speed),
            selected: (speed - currentSpeed).abs() < 0.01,
            onTap: () {
              Navigator.of(context).pop();
              onSelected(speed);
            },
          ),
      ],
    );
  }
}

/// Server / source selector sheet.
class NovaServerSheet extends StatelessWidget {
  const NovaServerSheet({
    super.key,
    required this.servers,
    required this.onSelected,
  });

  final List<NovaServerOption> servers;
  final ValueChanged<NovaServerOption> onSelected;

  @override
  Widget build(BuildContext context) {
    if (servers.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text('No alternative servers available',
              style: AppTypography.bodySub),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final server in servers)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _SheetOptionRow(
              title: server.name,
              subtitle: [
                if (server.provider.isNotEmpty) server.provider,
                if (server.quality.isNotEmpty) server.quality,
                server.isDub ? 'DUB' : 'SUB',
              ].join(' · '),
              selected: server.isSelected,
              onTap: () {
                Navigator.of(context).pop();
                onSelected(server);
              },
            ),
          ),
      ],
    );
  }
}

class _SheetOptionRow extends StatelessWidget {
  const _SheetOptionRow({
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppPressable(
      onTap: onTap,
      selected: selected,
      pressedScale: 0.985,
      color: AppTokens.layer,
      borderColor: AppTokens.stroke,
      selectedBorderColor: AppTokens.accentBorder,
      borderRadius: BorderRadius.circular(AppRadius.md),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: AppTypography.bodyStrong.copyWith(
                    color: selected ? AppTokens.accent : AppTokens.text,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle!, style: AppTypography.caption),
                  ),
              ],
            ),
          ),
          if (selected)
            Icon(Icons.check_circle_rounded, size: 20, color: AppTokens.accent),
        ],
      ),
    );
  }
}

class _SpeedChip extends StatelessWidget {
  const _SpeedChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppPressable(
      onTap: onTap,
      selected: selected,
      pressedScale: 0.96,
      color: AppTokens.layer,
      borderColor: AppTokens.stroke,
      selectedBorderColor: AppTokens.accentBorder,
      borderRadius: BorderRadius.circular(AppRadius.md),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Text(
        label,
        style: AppTypography.bodyStrong.copyWith(
          fontSize: 13.5,
          color: selected ? AppTokens.accent : AppTokens.text,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

enum AndroidStateKind {
  offline,
  error,
  empty,
  noResults,
  noEpisodes,
  noMessages,
  guest,
  locked,
  maintenance,
  permission,
  authError,
}

class AndroidStateView extends StatefulWidget {
  final AndroidStateKind kind;
  final String? title;
  final String? body;
  final String? footnote;
  final String? actionLabel;
  final Future<void> Function()? onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final bool compact;
  final bool scrollable;

  const AndroidStateView({
    super.key,
    required this.kind,
    this.title,
    this.body,
    this.footnote,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
    this.compact = false,
    this.scrollable = false,
  });

  const AndroidStateView.offline({
    super.key,
    required this.onAction,
    this.scrollable = false,
    this.compact = false,
  }) : kind = AndroidStateKind.offline,
       title = null,
       body = null,
       footnote = null,
       actionLabel = null,
       secondaryLabel = null,
       onSecondary = null;

  const AndroidStateView.error({
    super.key,
    this.onAction,
    this.body,
    this.scrollable = false,
    this.compact = false,
  }) : kind = AndroidStateKind.error,
       title = null,
       footnote = null,
       actionLabel = null,
       secondaryLabel = null,
       onSecondary = null;

  const AndroidStateView.empty({
    super.key,
    this.title,
    this.body,
    this.actionLabel,
    this.onAction,
    this.compact = false,
    this.scrollable = false,
  }) : kind = AndroidStateKind.empty,
       footnote = null,
       secondaryLabel = null,
       onSecondary = null;

  @override
  State<AndroidStateView> createState() => _AndroidStateViewState();
}

class _AndroidStateViewState extends State<AndroidStateView> {
  bool _busy = false;

  HugeIconData get _icon {
    switch (widget.kind) {
      case AndroidStateKind.offline:
        return AppIcons.wifiDisconnected01;
      case AndroidStateKind.error:
        return AppIcons.alert02;
      case AndroidStateKind.empty:
        return AppIcons.inbox;
      case AndroidStateKind.noResults:
        return AppIcons.search01;
      case AndroidStateKind.noEpisodes:
        return AppIcons.tv01;
      case AndroidStateKind.noMessages:
        return AppIcons.message01;
      case AndroidStateKind.guest:
        return AppIcons.userLock01;
      case AndroidStateKind.locked:
        return AppIcons.squareLock02;
      case AndroidStateKind.maintenance:
        return AppIcons.alertCircle;
      case AndroidStateKind.permission:
        return AppIcons.squareLock02;
      case AndroidStateKind.authError:
        return AppIcons.userBlock01;
    }
  }

  String _title(AppLocalizations loc) {
    if (widget.title != null) return widget.title!;
    switch (widget.kind) {
      case AndroidStateKind.offline:
        return loc.stateOfflineTitle;
      case AndroidStateKind.error:
        return loc.stateErrorGeneric;
      case AndroidStateKind.empty:
        return loc.stateEmpty;
      case AndroidStateKind.noResults:
        return loc.stateNoResultsTitle;
      case AndroidStateKind.noEpisodes:
        return loc.adNoEpisodesTitle;
      case AndroidStateKind.noMessages:
        return loc.stateNoMessagesTitle;
      case AndroidStateKind.guest:
        return loc.msgGuestTitle;
      case AndroidStateKind.locked:
        return loc.msgLockedTitle;
      case AndroidStateKind.maintenance:
        return loc.stateMaintenanceTitle;
      case AndroidStateKind.permission:
        return loc.statePermissionTitle;
      case AndroidStateKind.authError:
        return loc.stateAuthErrorTitle;
    }
  }

  String? _body(AppLocalizations loc) {
    if (widget.body != null) return widget.body;
    switch (widget.kind) {
      case AndroidStateKind.offline:
        return loc.stateOfflineGenericSub;
      case AndroidStateKind.error:
        return loc.stateOfflineGenericSub;
      case AndroidStateKind.empty:
        return null;
      case AndroidStateKind.noResults:
        return loc.stateNoResultsBody;
      case AndroidStateKind.noEpisodes:
        return loc.adNoEpisodesBody;
      case AndroidStateKind.noMessages:
        return loc.stateNoMessagesBody;
      case AndroidStateKind.guest:
        return loc.msgGuestBody;
      case AndroidStateKind.locked:
        return loc.msgLockedBody;
      case AndroidStateKind.maintenance:
        return loc.stateMaintenanceBody;
      case AndroidStateKind.permission:
        return loc.statePermissionBody;
      case AndroidStateKind.authError:
        return loc.stateAuthErrorBody;
    }
  }

  String? _actionLabel(AppLocalizations loc) {
    if (widget.actionLabel != null) return widget.actionLabel;
    if (widget.onAction == null) return null;
    switch (widget.kind) {
      case AndroidStateKind.offline:
      case AndroidStateKind.error:
      case AndroidStateKind.maintenance:
        return loc.btnRetryGeneric;
      case AndroidStateKind.locked:
        return loc.msgRecheckAccess;
      case AndroidStateKind.permission:
        return loc.stateOpenSettings;
      default:
        return loc.btnRetryGeneric;
    }
  }

  Future<void> _run() async {
    if (_busy || widget.onAction == null) return;
    setState(() => _busy = true);
    try {
      await widget.onAction!();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final body = _body(loc);
    final action = _actionLabel(loc);
    final retry =
        widget.actionLabel == null ||
        widget.actionLabel == loc.retry ||
        widget.actionLabel == loc.btnRetryGeneric;
    if (widget.compact &&
        retry &&
        widget.secondaryLabel == null &&
        widget.footnote == null) {
      final card = LayoutBuilder(
        builder: (context, constraints) {
          final gutter = AppSpacing.gutter(constraints.maxWidth);
          final colors = context.appColors;
          return AppSurface(
            margin: EdgeInsets.symmetric(horizontal: gutter, vertical: 4),
            padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 8, 12),
            child: Row(
              children: [
                AppIcon(_icon, color: colors.accent, size: AppIconSize.lg),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.title != null || body == null || body.isEmpty)
                        Text(_title(loc), style: palette.typography.bodyStrong),
                      if (body != null && body.isNotEmpty)
                        Text(body, style: palette.typography.bodySub),
                    ],
                  ),
                ),
                if (action != null)
                  if (_busy)
                    const SizedBox.square(
                      dimension: 48,
                      child: Center(child: AppLoading(size: 20)),
                    )
                  else
                    AppIconButton(
                      icon: AppIcons.refresh,
                      tooltip: action,
                      onPressed: _run,
                      tonal: true,
                    ),
              ],
            ),
          );
        },
      );
      return widget.scrollable
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [card],
            )
          : card;
    }
    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 32,
        vertical: widget.compact ? 20 : 48,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: widget.compact ? 64 : 92,
                height: widget.compact ? 64 : 92,
                decoration: BoxDecoration(
                  color: palette.accentSoft,
                  shape: BoxShape.circle,
                ),
                child: AppIcon(
                  _icon,
                  size: widget.compact ? 28 : 40,
                  color: palette.accent,
                ),
              ),
              SizedBox(height: widget.compact ? 14 : 22),
              Text(
                _title(loc),
                textAlign: TextAlign.center,
                style: palette.typography.subtitle,
              ),
              if (body != null && body.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  body,
                  textAlign: TextAlign.center,
                  style: palette.typography.bodySub,
                ),
              ],
              if (widget.footnote != null) ...[
                const SizedBox(height: 14),
                AppSurface(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  radius: AppRadius.md,
                  child: Text(
                    widget.footnote!,
                    textAlign: TextAlign.center,
                    style: palette.typography.caption,
                  ),
                ),
              ],
              if (action != null) ...[
                const SizedBox(height: 22),
                AppButton.primary(
                  label: action,
                  loading: _busy,
                  icon: widget.kind == AndroidStateKind.locked
                      ? AppIcons.refresh
                      : null,
                  onPressed: _run,
                ),
              ],
              if (widget.secondaryLabel != null) ...[
                const SizedBox(height: 8),
                AppButton.subtle(
                  label: widget.secondaryLabel!,
                  onPressed: widget.onSecondary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (widget.scrollable) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [content],
      );
    }
    return content;
  }
}

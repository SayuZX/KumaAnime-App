import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/settingPages/novaSummary.dart';
import 'package:material_ui/material_ui.dart';

import 'agreement.dart';
import 'catalog.dart';
import 'text.dart';

class PolicyDocumentView extends StatelessWidget {
  const PolicyDocumentView({
    super.key,
    required this.document,
    required this.contents,
    required this.anchors,
    required this.select,
    required this.query,
    required this.refresh,
    required this.onTop,
    required this.onSupport,
  });

  final PolicyDocument document;
  final GlobalKey contents;
  final Map<String, GlobalKey> anchors;
  final ValueChanged<String> select;
  final String query;
  final Widget refresh;
  final VoidCallback onTop, onSupport;

  Future<void> _copy(BuildContext context, String id) async {
    final text = PolicyText.of(context);
    try {
      await Clipboard.setData(
        ClipboardData(text: document.link(text.language, id).toString()),
      );
      if (context.mounted) AppNotification.success(text.copied);
    } on PlatformException {
      if (context.mounted) AppNotification.error(text.copyFailed);
    } on MissingPluginException {
      if (context.mounted) AppNotification.error(text.copyFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = colors.typography;
    final text = PolicyText.of(context);
    final current = document.current;
    final body = type.body.copyWith(
      fontSize: type.subtitle.fontSize,
      height: 1.6,
    );
    final pattern = query.isEmpty
        ? null
        : RegExp(RegExp.escape(query), caseSensitive: false);

    Widget marked(String content, TextStyle style) {
      if (pattern == null) return Text(content, style: style);
      final spans = <TextSpan>[];
      content.splitMapJoin(
        pattern,
        onMatch: (match) {
          spans.add(
            TextSpan(
              text: match[0],
              style: TextStyle(
                backgroundColor: colors.accent,
                color: colors.onAccent,
              ),
            ),
          );
          return '';
        },
        onNonMatch: (rest) {
          spans.add(TextSpan(text: rest));
          return '';
        },
      );
      return Text.rich(TextSpan(children: spans), style: style);
    }

    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (current.effective == null) ...[
            Text(
              text.review,
              style: type.bodyStrong.copyWith(color: colors.textSub),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          Semantics(header: true, child: marked(document.title, type.display)),
          const SizedBox(height: AppSpacing.md),
          marked(document.summary, body),
          const SizedBox(height: AppSpacing.md),
          Text(
            'v${current.version} · ${text.updated(current.updated)}\n${text.effective(current.effective)}',
            style: type.bodySub.copyWith(height: 1.55),
          ),
          const SizedBox(height: AppSpacing.xxxl),
          Semantics(
            key: contents,
            header: true,
            child: Text(text.contents, style: type.subtitle),
          ),
          const SizedBox(height: AppSpacing.xs),
          SelectionContainer.disabled(
            child: Column(
              children: [
                for (final (index, section) in document.sections.indexed)
                  InkWell(
                    onTap: () => select(section.id),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: AppSpacing.touchTarget,
                      ),
                      child: Row(
                        children: [
                          Text('${index + 1}.', style: type.bodySub),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Text(section.title, style: type.bodyStrong),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          AppIcon(
                            AppIcons.arrowDown01,
                            color: colors.textSub,
                            size: AppIconSize.sm,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          for (final section in document.sections) ...[
            const SizedBox(height: AppSpacing.xxxl),
            Row(
              key: anchors[section.id],
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: marked(section.title, type.title),
                  ),
                ),
                AppIconButton(
                  icon: AppIcons.link01,
                  color: colors.textSub,
                  tooltip: text.copy,
                  onPressed: () => _copy(context, section.id),
                ),
              ],
            ),
            for (final paragraph in section.body.split('\n\n')) ...[
              const SizedBox(height: AppSpacing.sm),
              marked(paragraph, body),
            ],
          ],
          const SizedBox(height: AppSpacing.xxxl),
          if (document.slug == 'messages') const PolicyAgreement(),
          ExpansionTile(
            title: Text(text.history, style: type.subtitle),
            tilePadding: EdgeInsets.zero,
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final change in document.history) ...[
                Text(
                  'v${change.version} · ${text.updated(change.updated)}',
                  style: type.bodyStrong,
                ),
                Text(text.effective(change.effective), style: type.bodySub),
                const SizedBox(height: AppSpacing.sm),
                Text(change.change, style: type.body),
                const SizedBox(height: AppSpacing.lg),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: AppSpacing.sm,
            children: [
              TextButton.icon(
                onPressed: document.slug == 'support'
                    ? () => NovaLinks.openSupport(context)
                    : onSupport,
                icon: const AppIcon(AppIcons.customerSupport),
                label: Text(
                  document.slug == 'support'
                      ? AppLocalizations.of(context).supportChatTitle
                      : text.contact,
                ),
              ),
              TextButton.icon(
                onPressed: onTop,
                icon: const AppIcon(AppIcons.arrowUp01),
                label: Text(text.top),
              ),
            ],
          ),
          if (document.slug == 'support')
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () =>
                    NovaLinks.open(context, '${NovaLinks.repository}/issues'),
                child: const Text('GitHub Issues'),
              ),
            ),
          Align(alignment: AlignmentDirectional.centerStart, child: refresh),
        ],
      ),
    );
  }
}

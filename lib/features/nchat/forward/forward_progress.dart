import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaChatCard;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

import 'forward_batch.dart';

class ForwardProgress extends StatefulWidget {
  const ForwardProgress({super.key, required this.batch});
  final ForwardBatch batch;

  @override
  State<ForwardProgress> createState() => _ForwardProgressState();
}

class _ForwardProgressState extends State<ForwardProgress> {
  ForwardBatch get batch => widget.batch;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  @override
  void dispose() {
    batch.dispose();
    super.dispose();
  }

  Future<void> _run([String? only]) async {
    if (batch.running) return;
    if (only == null) {
      await batch.run();
    } else {
      await batch.retry(only);
    }
    if (mounted &&
        batch.complete &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: batch,
      builder: (context, _) => PopScope(
        canPop: !batch.running,
        child: Scaffold(
          backgroundColor: context.appColors.background,
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: NChatTokens.maxBubbleWidth,
                ),
                child: CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: AppSpacing.cardInsets,
                      sliver: SliverToBoxAdapter(
                        child: NovaChatCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                batch.running
                                    ? loc.ncSending
                                    : batch.paused
                                    ? loc.nfwdStopped
                                    : loc.msgForwardTitle,
                                style: AppTypography.title,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              LinearProgressIndicator(
                                value: batch.sent / batch.total,
                                backgroundColor: AppTokens.layerAlt,
                                color: NChatTokens.accent,
                                semanticsLabel: loc.msgForwardTitle,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  loc.nfwdProgress(batch.sent, batch.total),
                                  style: AppTypography.bodyStrong,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              if (batch.running)
                                AppButton.subtle(
                                  label: batch.paused
                                      ? loc.nfwdStopPending
                                      : loc.nfwdStop,
                                  onPressed: batch.paused ? null : batch.pause,
                                )
                              else ...[
                                if (!batch.complete)
                                  AppButton.primary(
                                    key: const ValueKey('nchat-forward-retry'),
                                    icon: AppIcons.refresh,
                                    label: loc.retry,
                                    onPressed: _run,
                                  ),
                                AppButton.subtle(
                                  label: MaterialLocalizations.of(context)
                                      .closeButtonLabel,
                                  onPressed: () =>
                                      Navigator.of(context).pop(batch.complete),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    SliverList.builder(
                      itemCount: batch.targets.length,
                      itemBuilder: (context, index) {
                        final target = batch.targets[index];
                        final id = target.conversationId;
                        final sent = batch.sentTo(id);
                        final failure = batch.failureFor(id);
                        final status = switch (failure) {
                          ForwardFailure.restricted => loc.nfwdNoPermission,
                          ForwardFailure.throttled => loc.nfwdTryLater,
                          ForwardFailure.failed => loc.msgSendFailed,
                          null => null,
                        };
                        return ListTile(
                          key: ValueKey('delivery-$id'),
                          leading: FluentAvatar(
                            name: target.name,
                            avatar: target.avatar,
                            userId: target.peerUid.isEmpty ? null : target.peerUid,
                            inChat: true,
                            size: AppSpacing.buttonHeight,
                          ),
                          title: Text(
                            target.name,
                            style: AppTypography.bodyStrong,
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                loc.nfwdProgress(sent, batch.messages.length),
                                style: AppTypography.bodySub,
                              ),
                              if (status != null)
                                Text(
                                  status,
                                  style: AppTypography.caption.copyWith(
                                    color: AppTokens.danger,
                                  ),
                                ),
                            ],
                          ),
                          trailing: failure != null
                              ? IconButton(
                                  key: ValueKey('retry-$id'),
                                  tooltip: '${loc.retry}: ${target.name}',
                                  onPressed: batch.running
                                      ? null
                                      : () => _run(id),
                                  icon: AppIcon(
                                    AppIcons.refresh,
                                    color: NChatTokens.accent,
                                  ),
                                )
                              : sent == batch.messages.length
                              ? AppIcon(
                                  AppIcons.checkmarkCircle02,
                                  color: AppTokens.success,
                                )
                              : batch.current == id
                              ? AppIcon(
                                  AppIcons.sent,
                                  color: NChatTokens.accent,
                                )
                              : null,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

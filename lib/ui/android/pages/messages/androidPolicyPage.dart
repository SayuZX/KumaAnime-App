import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/messages/chatPolicyService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

class _PolicySection {
  const _PolicySection(this.icon, this.title, this.body);
  final Object icon;
  final String title;
  final String body;
}

class AndroidPolicyPage extends StatefulWidget {
  final VoidCallback onAccepted;
  final VoidCallback onBack;

  const AndroidPolicyPage({
    super.key,
    required this.onAccepted,
    required this.onBack,
  });

  @override
  State<AndroidPolicyPage> createState() => _AndroidPolicyPageState();
}

class _AndroidPolicyPageState extends State<AndroidPolicyPage> {
  final _scrollController = ScrollController();
  bool _scrolledToEnd = false;
  double _readProgress = 0;
  bool _agreed = false;
  bool _accepting = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final max = position.maxScrollExtent;
    final progress = max <= 0 ? 1.0 : (position.pixels / max).clamp(0.0, 1.0);
    final atEnd = max <= 0 || position.pixels >= max - 24;
    if (progress == _readProgress && atEnd == _scrolledToEnd) return;
    setState(() {
      _readProgress = progress;
      if (atEnd) _scrolledToEnd = true;
    });
  }

  Future<void> _continue() async {
    if (_accepting) return;
    final loc = AppLocalizations.of(context);
    setState(() => _accepting = true);
    final ok = await ChatPolicyService.instance.accept();
    if (!mounted) return;
    setState(() => _accepting = false);
    if (ok) {
      widget.onAccepted();
    } else {
      AppNotification.error(loc.chatpAcceptFailed);
    }
  }

  List<_PolicySection> _sections(AppLocalizations loc) => [
    _PolicySection(AppIcons.userGroup, loc.chatpSec1Title, loc.chatpSec1Body),
    _PolicySection(AppIcons.lock, loc.chatpSec2Title, loc.chatpSec2Body),
    _PolicySection(AppIcons.spam, loc.chatpSec3Title, loc.chatpSec3Body),
    _PolicySection(AppIcons.flag02, loc.chatpSec4Title, loc.chatpSec4Body),
    _PolicySection(AppIcons.userBlock01, loc.chatpSec5Title, loc.chatpSec5Body),
    _PolicySection(
      AppIcons.databaseLocked,
      loc.chatpSec6Title,
      loc.chatpSec6Body,
    ),
    _PolicySection(AppIcons.refresh, loc.chatpSec7Title, loc.chatpSec7Body),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final sections = _sections(loc);
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: EdgeInsets.only(top: topPad, left: 6, right: 16),
          decoration: BoxDecoration(
            color: palette.background,
            border: Border(bottom: BorderSide(color: palette.stroke)),
          ),
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                AppIconButton(
                  icon: AppIcons.arrowLeft01,
                  onPressed: widget.onBack,
                  tooltip: loc.settingsBackToApp,
                ),
                const SizedBox(width: 2),
                AppIcon(
                  AppIcons.shield01,
                  color: NChatTokens.accent,
                  size: AppIconSize.md,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    loc.chatpTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: palette.typography.subtitle,
                  ),
                ),
                _versionPill(loc),
              ],
            ),
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: AppSurface(
                  margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _readProgressBar(),
                      Expanded(
                        child: Scrollbar(
                          controller: _scrollController,
                          thumbVisibility: true,
                          child: ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                            itemCount: sections.length + 2,
                            itemBuilder: (context, index) {
                              if (index == 0) return _hero(loc);
                              if (index == sections.length + 1) {
                                return Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Center(
                                    child: Text(
                                      loc.chatpEnd,
                                      style: palette.typography.caption
                                          .copyWith(
                                            color: palette.textSub.withValues(
                                              alpha: 0.6,
                                            ),
                                          ),
                                    ),
                                  ),
                                );
                              }
                              return _sectionTile(sections[index - 1]);
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (!_scrolledToEnd)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Container(
                      height: 48,
                      margin: const EdgeInsets.only(bottom: 1),
                      decoration: BoxDecoration(
                        borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(AppRadius.lg),
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            palette.sheet.withValues(alpha: 0),
                            palette.sheet,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, AppSpacing.lg + bottomPad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_scrolledToEnd)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AppIcon(
                        AppIcons.arrowDown01,
                        size: AppIconSize.xs,
                        color: palette.textSub,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          loc.chatpScrollHint,
                          textAlign: TextAlign.center,
                          style: palette.typography.caption,
                        ),
                      ),
                    ],
                  ),
                ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(
                    color: _agreed ? palette.accentBorder : Colors.transparent,
                    width: 1.4,
                  ),
                ),
                child: AppSurface(
                  padding: EdgeInsets.zero,
                  radius: AppRadius.md,
                  color: _agreed ? palette.accentSoft : null,
                  border: !_agreed,
                  child: Material(
                    color: Colors.transparent,
                    child: CheckboxListTile(
                      value: _agreed,
                      onChanged: _scrolledToEnd
                          ? (v) => setState(() => _agreed = v ?? false)
                          : null,
                      activeColor: NChatTokens.accent,
                      checkColor: NChatTokens.onAccent,
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        loc.chatpAgree,
                        style: palette.typography.body.copyWith(
                          fontSize: 13,
                          color: _scrolledToEnd
                              ? palette.text
                              : palette.textSub.withValues(alpha: 0.5),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              AppButton.primary(
                label: loc.chatpContinue,
                icon: AppIcons.checkmarkCircle02,
                expand: true,
                loading: _accepting,
                onPressed: _agreed && !_accepting ? _continue : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _versionPill(AppLocalizations loc) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppTokens.accentSoft,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Text(
        loc.chatpVersionLine(ChatPolicyService.currentVersion),
        style: AppTypography.caption.copyWith(
          color: NChatTokens.accent,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _readProgressBar() {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppRadius.lg),
      ),
      child: SizedBox(
        height: 3,
        child: Stack(
          children: [
            Positioned.fill(child: Container(color: AppTokens.layerAlt)),
            TweenAnimationBuilder<double>(
              duration: const Duration(milliseconds: 120),
              tween: Tween(begin: 0, end: _readProgress),
              builder: (context, value, child) => FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: value,
                child: child,
              ),
              child: Container(color: NChatTokens.accent),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hero(AppLocalizations loc) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppTokens.accentSoft,
              shape: BoxShape.circle,
            ),
            child: AppIcon(
              AppIcons.shield01,
              color: NChatTokens.accent,
              size: AppIconSize.lg,
            ),
          ),
          const SizedBox(height: 14),
          Text(loc.chatpTitle, style: AppTypography.title),
          const SizedBox(height: 6),
          Text(
            loc.chatpIntro,
            style: AppTypography.bodySub.copyWith(height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _sectionTile(_PolicySection section) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            margin: const EdgeInsets.only(top: 2),
            decoration: BoxDecoration(
              color: AppTokens.layerAlt,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: AppIcon(
              section.icon,
              size: AppIconSize.inline,
              color: NChatTokens.accent,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  section.title,
                  style: AppTypography.bodyStrong.copyWith(fontSize: 14),
                ),
                const SizedBox(height: 6),
                Text(
                  section.body,
                  style: AppTypography.bodySub.copyWith(height: 1.6),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

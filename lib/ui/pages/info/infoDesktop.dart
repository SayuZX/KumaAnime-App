import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/downloader/downloadManager.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart' show pickTitle;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/models/widgets/ContextMenu.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/commonInfo.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/detailHero.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/infoSection.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/watchSection.dart';
import 'package:kumaanime/ui/models/widgets/skeletons/skeletons.dart';
import 'package:provider/provider.dart';

class InfoDesktop extends StatefulWidget {
  const InfoDesktop({super.key});

  @override
  State<InfoDesktop> createState() => _InfoDesktopState();
}

class _InfoDesktopState extends State<InfoDesktop> {
  static const splitWidth = 1080;
  bool _episodes = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final provider = context.watch<InfoProvider>();
    final size = MediaQuery.sizeOf(context);
    final loc = AppLocalizations.of(context);
    if (provider.infoLoadError || !provider.dataLoaded) {
      return Scaffold(
        backgroundColor: palette.background,
        appBar: AppBar(backgroundColor: palette.background, foregroundColor: palette.text),
        body: provider.infoLoadError
            ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(loc.imError, style: palette.typography.subtitle),
                const SizedBox(height: 16),
                AppButton.primary(label: loc.imGoBack, onPressed: () => Navigator.of(context).maybePop()),
              ]))
            : const InfoPageDesktopSkeleton(),
      );
    }
    final title = pickTitle(provider.data.title);
    final gutter = AppSpacing.gutter(size.width);
    Future<void> saveBanner() async {
      final data = provider.data;
      final image = (data.banner?.isNotEmpty ?? false) ? data.banner! : data.cover;
      try {
        await DownloadManager().addDownloadTask(image, '$title-Banner');
        AppNotification.success(loc.imBannerSaved);
      } catch (_) {
        AppNotification.error(loc.imBannerSaveError);
      }
    }
    return Scaffold(
      backgroundColor: palette.background,
      body: DetailView(
        title: title,
        onSaveBanner: saveBanner,
        hero: ContextMenu(
          menuItems: [FluentMenuEntry(icon: Icons.download, label: loc.usDownload, onTap: saveBanner)],
          child: CommonInfo(provider: provider, splitWidth: splitWidth),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 24),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: FluentSegmented<bool>(
                    margin: EdgeInsets.zero,
                    values: const [false, true],
                    selected: _episodes,
                    labelOf: (play) => play ? loc.adEpisodesTab : loc.adAboutTab,
                    onChanged: (play) => setState(() => _episodes = play),
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              child: _episodes
                  ? WatchSection(provider: provider, size: size, splitWidth: splitWidth)
                  : InfoSection(provider: provider, size: size, splitWidth: splitWidth),
            ),
          ),
        ],
      ),
    );
  }
}

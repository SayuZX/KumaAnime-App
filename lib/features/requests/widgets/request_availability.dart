import 'dart:async';

import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/request_catalog.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/admin/admin.dart' show reportContent;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/features/content/browse/browse.dart'
    show NovaContentDetailPage;
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/pages/music/musicDetailPages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

RequestCatalog requestCatalogOf(
  BuildContext context,
  RequestCategory category,
) => category == RequestCategory.music
    ? RequestCatalog.forMusic(context.read<MusicController?>()?.repository)
    : RequestCatalog.shared;

class RequestAvailability extends StatefulWidget {
  const RequestAvailability({
    super.key,
    required this.request,
    this.selected,
    this.catalog,
  });

  final ContentRequest request;
  final RequestSuggestion? selected;
  final RequestCatalog? catalog;

  @override
  State<RequestAvailability> createState() => _RequestAvailabilityState();
}

class _RequestAvailabilityState extends State<RequestAvailability> {
  Timer? _timer;
  int _revision = 0;
  NovaMatch? _match;
  bool _pending = true;
  bool _failed = false;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(RequestAvailability oldWidget) {
    super.didUpdateWidget(oldWidget);
    final a = oldWidget.request, b = widget.request;
    if (a.id != b.id ||
        a.category != b.category ||
        a.type != b.type ||
        a.title != b.title ||
        a.year != b.year ||
        a.creator != b.creator ||
        a.count != b.count ||
        a.releaseStatus != b.releaseStatus ||
        a.contentId != b.contentId ||
        a.status != b.status ||
        oldWidget.selected != widget.selected ||
        oldWidget.catalog != widget.catalog) {
      _schedule();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _schedule() {
    _timer?.cancel();
    _revision++;
    _pending = true;
    _failed = false;
    _match = null;
    _timer = Timer(const Duration(milliseconds: 350), _check);
  }

  Future<void> _check() async {
    final revision = _revision;
    final request = widget.request;
    final catalog =
        widget.catalog ?? requestCatalogOf(context, request.category);
    try {
      final match = await catalog.available(request, selected: widget.selected);
      if (!mounted || revision != _revision) return;
      setState(() {
        _match = match;
        _pending = false;
      });
    } catch (_) {
      if (!mounted || revision != _revision) return;
      setState(() {
        _pending = false;
        _failed = true;
      });
    }
  }

  Future<void> _open({Uri? link}) async {
    if (_opening) return;
    setState(() => _opening = true);
    final loc = AppLocalizations.of(context);
    try {
      if (link != null) {
        if (!await launchUrl(link, mode: LaunchMode.externalApplication)) {
          throw StateError('Link not opened');
        }
        return;
      }
      switch (_match!) {
        case NovaListing(:final item):
          await AndroidRoutes.push<void>(
            context,
            NovaContentDetailPage(id: item.id, initial: item),
          );
        case NovaTrack(:final track):
          await AndroidRoutes.push<void>(
            context,
            MusicCollectionPage(
              initialTracks: [track],
              initialTitle: track.title,
              initialSubtitle: track.artist,
              initialThumbnail: track.art,
            ),
          );
      }
    } catch (_) {
      if (mounted) AppNotification.error(loc.caOpenError);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final link =
        widget.request.status == RequestStatus.completed &&
            widget.request.contentId.isEmpty
        ? requestHttpsUri(widget.request.contentUrl)
        : null;
    final found = _match != null;
    final listing = _match is NovaListing && !(_match as NovaListing).available;
    final message = _pending
        ? loc.caChecking
        : _failed
        ? loc.caCatalogError
        : listing
        ? loc.caMetadataOnly
        : found
        ? loc.caAvailable
        : loc.caNoMatch;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (link != null)
            AppButton.secondary(
              icon: AppIcons.linkSquare02,
              expand: true,
              label: loc.caOpenLink(link.host),
              onPressed: _opening ? null : () => _open(link: link),
            ),
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Row(
                children: [
                  if (_pending)
                    const AppLoading(size: AppIconSize.sm)
                  else
                    AppIcon(
                      found && !listing
                          ? AppIcons.checkmarkCircle02
                          : AppIcons.informationCircle,
                      color: found && !listing
                          ? colors.success
                          : colors.textSub,
                      size: AppIconSize.sm,
                    ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      message,
                      style: found
                          ? colors.typography.bodyStrong
                          : colors.typography.bodySub,
                    ),
                  ),
                  if (_failed)
                    AppIconButton(
                      icon: AppIcons.refresh,
                      tooltip: loc.retry,
                      onPressed: () => setState(_schedule),
                    ),
                ],
              ),
            ),
          ),
          if (found)
            AppButton.secondary(
              icon: AppIcons.arrowRight01,
              expand: true,
              label: listing ? loc.caViewDetails : loc.caOpen,
              onPressed: _opening ? null : () => _open(),
            ),
          if (_match case NovaListing(:final item)
              when widget.request.id.isNotEmpty)
            AppButton.subtle(
              icon: AppIcons.flag02,
              label: loc.caReport,
              onPressed: _opening ? null : () => reportContent(context, item),
            ),
        ],
      ),
    );
  }
}

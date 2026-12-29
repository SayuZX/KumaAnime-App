import 'dart:async';

import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/animeRequestService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/requests/widgets/request_availability.dart';
import 'package:kumaanime/features/requests/widgets/request_shared.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:material_ui/material_ui.dart';

import 'androidRequestFormPage.dart';
import 'requestCommentThread.dart';
import 'requestDetails.dart';
import 'requestReviewPanel.dart';

class AndroidRequestDetailPage extends StatefulWidget {
  final ContentRequest request;

  const AndroidRequestDetailPage({super.key, required this.request});

  @override
  State<AndroidRequestDetailPage> createState() =>
      _AndroidRequestDetailPageState();
}

class _AndroidRequestDetailPageState extends State<AndroidRequestDetailPage> {
  final _service = AnimeRequestService.instance;
  late ContentRequest _request = widget.request;
  StreamSubscription<ContentRequest?>? _subscription;
  bool _canModerate = false;
  bool _cancelling = false;
  bool _missing = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  void _connect() {
    _subscription?.cancel();
    _subscription = null;
    _canModerate = false;
    _error = null;
    if (!_service.available) return;
    _subscription = _service
        .watchRequest(widget.request.id)
        .listen(
          (request) => setState(() {
            _error = null;
            _missing = request == null;
            if (request != null) _request = request;
          }),
          onError: (Object error) => setState(() => _error = error),
        );
    _checkRole();
  }

  Future<void> _checkRole() async {
    final subscription = _subscription;
    try {
      final allowed = await _service.canModerate();
      if (mounted && subscription == _subscription && allowed) {
        setState(() => _canModerate = true);
      }
    } catch (error) {
      if (!mounted || subscription != _subscription) return;
      final loc = AppLocalizations.of(context);
      AppNotification.error(
        requestFailure(loc, error),
        actionLabel: loc.retry,
        onAction: () {
          if (mounted) _checkRole();
        },
      );
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _cancel() async {
    final loc = AppLocalizations.of(context);
    final id = loc.localeName.startsWith('id');
    final confirmed = await AppDialog.confirm(
      context,
      title: id ? 'Batalkan permintaan?' : 'Cancel request?',
      body: _request.title,
      confirmLabel: id ? 'Ya, batalkan' : 'Cancel request',
      cancelLabel: id ? 'Pertahankan' : 'Keep request',
      danger: true,
    );
    if (!mounted || !confirmed || !_request.editable || _missing) return;
    setState(() => _cancelling = true);
    try {
      await _service.cancel(_request.id);
      if (mounted)
        AppNotification.success(
          requestStatusLabel(RequestStatus.cancelled, loc),
        );
    } catch (error) {
      if (mounted) AppNotification.error(requestFailure(loc, error));
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final id = loc.localeName.startsWith('id');
    final online =
        _service.available && _subscription != null && _error == null;
    final owner = _service.uid == _request.requesterId;
    final review = id ? 'Kelola permintaan' : 'Manage request';
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        scrolledUnderElevation: 0,
        elevation: 0,
        leading: AppIconButton(
          icon: AppIcons.arrowLeft01,
          tooltip: loc.reqBack,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(loc.reqDetail, style: colors.typography.subtitle),
      ),
      body: SafeArea(
        top: false,
        child: _missing
            ? Center(
                child: Text(
                  id ? 'Permintaan tidak ditemukan' : 'Request not found',
                  style: colors.typography.body,
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: RequestDiscussion(
                    request: _request,
                    online: online,
                    canModerate: _canModerate,
                    header: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!online) ...[
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _error == null
                                      ? loc.reqUnavailable
                                      : loc.stateErrorGeneric,
                                  style: colors.typography.bodySub,
                                ),
                              ),
                              const SizedBox(width: 8),
                              AppIconButton(
                                icon: AppIcons.refresh,
                                tooltip: loc.retry,
                                onPressed: () => setState(_connect),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],
                        RequestHeadline(request: _request),
                        if (online)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                RequestVoteButton(request: _request),
                                if (owner && _request.editable) ...[
                                  AppButton.secondary(
                                    label: loc.reqCommentEdit,
                                    icon: AppIcons.edit02,
                                    onPressed: _cancelling
                                        ? null
                                        : () => AndroidRoutes.push<String>(
                                            context,
                                            AndroidRequestFormPage(
                                              request: _request,
                                            ),
                                          ),
                                  ),
                                  AppButton.subtleDanger(
                                    label: loc.reqCommentCancel,
                                    loading: _cancelling,
                                    onPressed: _cancel,
                                  ),
                                ],
                                if (!owner &&
                                    _canModerate &&
                                    (_request.active ||
                                        _request.status ==
                                            RequestStatus.completed))
                                  AppButton.secondary(
                                    icon: AppIcons.securityCheck,
                                    label: review,
                                    onPressed: () => AppBottomSheet.show<void>(
                                      context,
                                      title: review,
                                      isDismissible: false,
                                      child: RequestReviewPanel(
                                        request: _request,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              loc.reqVotes(_request.votes),
                              style: colors.typography.bodySub,
                            ),
                          ),
                        RequestAvailability(request: _request),
                        RequestDetails(request: _request),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

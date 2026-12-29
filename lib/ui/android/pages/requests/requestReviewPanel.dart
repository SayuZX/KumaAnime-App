import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/animeRequestService.dart';
import 'package:kumaanime/core/requests/request_metadata.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/requests/widgets/request_form_fields.dart';
import 'package:kumaanime/features/requests/widgets/request_shared.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class RequestReviewPanel extends StatefulWidget {
  const RequestReviewPanel({super.key, required this.request});

  final ContentRequest request;

  static List<RequestStatus> choices(RequestStatus current) =>
      switch (current) {
        RequestStatus.rejected || RequestStatus.cancelled => const [],
        RequestStatus.completed => const [RequestStatus.completed],
        _ => [
          if (current == RequestStatus.pending) RequestStatus.pending,
          if (current != RequestStatus.processing) RequestStatus.underReview,
          RequestStatus.processing,
          RequestStatus.completed,
          RequestStatus.rejected,
        ],
      };

  @override
  State<RequestReviewPanel> createState() => _RequestReviewPanelState();
}

class _RequestReviewPanelState extends State<RequestReviewPanel> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  late final _url = TextEditingController(text: widget.request.contentUrl);
  late var _status = widget.request.status;
  late var _priority = widget.request.priority;
  late final _minimum = widget.request.progress.clamp(0, 99);
  late final _progress = ValueNotifier<int>(_minimum);
  bool _saving = false;

  int get _effectiveProgress => switch (_status) {
    RequestStatus.completed => 100,
    RequestStatus.processing || RequestStatus.underReview => _progress.value,
    _ => 0,
  };

  @override
  void dispose() {
    _reason.dispose();
    _url.dispose();
    _progress.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final loc = AppLocalizations.of(context);
    setState(() => _saving = true);
    try {
      await AnimeRequestService.instance.review(
        widget.request.id,
        status: _status,
        priority: _priority,
        progress: _effectiveProgress,
        rejectionReason: _status == RequestStatus.rejected
            ? _reason.text.trim()
            : '',
        contentUrl: _status == RequestStatus.completed ? _url.text.trim() : '',
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      AppNotification.success(
        loc.localeName.startsWith('id')
            ? 'Permintaan diperbarui'
            : 'Request updated',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppNotification.error(requestFailure(loc, error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final id = loc.localeName.startsWith('id');
    final colors = context.appColors;
    final text = colors.typography;
    final choices = RequestReviewPanel.choices(widget.request.status);
    final complete = _status == RequestStatus.completed;
    final reject = _status == RequestStatus.rejected;
    if (choices.isEmpty) return const SizedBox.shrink();
    return PopScope(
      canPop: !_saving,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.request.title, style: text.bodyStrong),
            const SizedBox(height: 16),
            Text(loc.reqStatus, style: text.bodySub),
            const SizedBox(height: 8),
            RequestOptionChips<RequestStatus>(
              options: choices,
              value: _status,
              labelOf: (status) => requestStatusLabel(status, loc),
              selectedColorOf: (status) =>
                  status == RequestStatus.rejected ? colors.danger : null,
              enabled: !_saving,
              onChanged: (status) => setState(() => _status = status),
            ),
            const SizedBox(height: 16),
            Text(loc.reqPriority, style: text.bodySub),
            const SizedBox(height: 8),
            RequestOptionChips<RequestPriority>(
              options: RequestPriority.values,
              value: _priority,
              labelOf: (priority) => requestPriorityLabel(priority, loc),
              enabled: !_saving,
              onChanged: (priority) => setState(() => _priority = priority),
            ),
            const SizedBox(height: 16),
            if (!reject)
              ValueListenableBuilder<int>(
                valueListenable: _progress,
                builder: (_, progress, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${loc.reqProgress} · $_effectiveProgress%',
                      style: text.bodyStrong,
                    ),
                    if ((_status == RequestStatus.underReview ||
                            _status == RequestStatus.processing) &&
                        _minimum < 99)
                      Slider(
                        max: 100,
                        divisions: 100,
                        value: progress.toDouble(),
                        activeColor: colors.accent,
                        semanticFormatterCallback: (value) => '${value.round()}%',
                        onChanged: _saving
                            ? null
                            : (value) => _progress.value =
                                  value.round().clamp(_minimum, 99),
                      ),
                  ],
                ),
              ),
            if (complete) ...[
              const SizedBox(height: 16),
              TextFormField(
                key: const ValueKey('contentUrl'),
                controller: _url,
                enabled: !_saving,
                keyboardType: TextInputType.url,
                maxLength: RequestLimits.url,
                autocorrect: false,
                style: text.body,
                decoration: InputDecoration(
                  labelText: id ? 'Tautan konten' : 'Content link',
                  hintText: 'https://',
                  errorMaxLines: 3,
                ),
                validator: (value) {
                  if (requestHttpsUri(value!.trim()) == null) {
                    return id
                        ? 'Masukkan tautan HTTPS yang valid'
                        : 'Enter a valid HTTPS link';
                  }
                  return null;
                },
              ),
            ],
            if (reject)
              TextFormField(
                key: const ValueKey('rejectionReason'),
                controller: _reason,
                enabled: !_saving,
                maxLength: 1000,
                minLines: 2,
                maxLines: 5,
                style: text.body,
                decoration: InputDecoration(
                  labelText: id ? 'Alasan penolakan' : 'Rejection reason',
                  errorMaxLines: 3,
                ),
                validator: (value) =>
                    value!.trim().isEmpty || value.trim().length > 1000
                    ? (id
                          ? 'Jelaskan alasan penolakan (1–1000 karakter)'
                          : 'Explain the rejection (1–1000 characters)')
                    : null,
              ),
            const SizedBox(height: 16),
            AppButton(
              label: switch (_status) {
                RequestStatus.rejected =>
                  id ? 'Tolak permintaan' : 'Reject request',
                RequestStatus.completed
                    when widget.request.status != RequestStatus.completed =>
                  id ? 'Tandai selesai' : 'Mark complete',
                _ => loc.reqCommentSave,
              },
              variant: reject
                  ? AppButtonVariant.danger
                  : AppButtonVariant.primary,
              expand: true,
              loading: _saving,
              onPressed: _save,
            ),
            AppButton.text(
              label: loc.reqCommentCancel,
              onPressed: _saving ? null : () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}

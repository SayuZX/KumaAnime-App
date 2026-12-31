part of 'center.dart';

class _Decision extends StatefulWidget {
  const _Decision({
    required this.feed,
    required this.choices,
    required this.id,
    required this.uid,
  });
  final _LiveViewState feed;
  final Map<String, String> choices;
  final String id, uid;

  @override
  State<_Decision> createState() => _DecisionState();
}

class _DecisionState extends State<_Decision> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  String? _decision;
  bool _saving = false;
  Object? _error;

  @override
  void didUpdateWidget(_Decision oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.id != oldWidget.id ||
        widget.uid != oldWidget.uid ||
        !widget.choices.containsKey(_decision)) {
      _decision = null;
    }
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _review(String decision) {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _decision = decision;
      _error = null;
    });
  }

  Future<void> _confirm() async {
    final action = widget.choices[_decision];
    final feed = widget.feed;
    if (action == null || _saving || !feed._current || feed._loading) return;
    feed.setSaving(true);
    setState(() => _saving = true);
    try {
      await feed.request.repository.request(action, {
        'id': widget.id,
        'reason': _reason.text.trim(),
        if (action != 'revoke') 'decision': _decision,
      });
    } on Exception catch (failure) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = failure;
        });
        feed.setSaving(false);
        feed._refresh();
      }
      return;
    }
    if (!mounted) return;
    if (!feed._current) {
      feed._refresh();
      return;
    }
    AppNotification.success(AppLocalizations.of(context).modLabel('saved'));
    Navigator.pop(context, _decision);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final decision = _decision;
    String label(String code) => l.modLabel(switch (code) {
      'approved' => 'approve',
      'rejected' => 'reject',
      _ => code,
    });
    final enabled = !_saving && !widget.feed._loading;
    return PopScope<String>(
      canPop: !_saving,
      child: NovaSection(
        title: widget.choices.containsValue('review')
            ? l.modLabel('review')
            : l.modLabel('decision'),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.sm,
            children: [
              if (decision == null) ...[
                StandingReasonField(
                  controller: _reason,
                  label: l.modLabel('reason'),
                  enabled: !_saving,
                ),
                for (final choice in widget.choices.keys)
                  AppButton(
                    key: ValueKey('decision.$choice'),
                    label: label(choice),
                    variant: switch (choice) {
                      'ban' || 'revoke' => AppButtonVariant.subtleDanger,
                      'claim' || 'approved' => AppButtonVariant.primary,
                      _ => AppButtonVariant.secondary,
                    },
                    expand: true,
                    onPressed: enabled ? () => _review(choice) : null,
                  ),
              ] else ...[
                AppSurface(
                  padding: AppSpacing.cardInsets,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppSpacing.sm,
                    children: [
                      Text(
                        label(decision),
                        style: context.appColors.typography.bodyStrong,
                      ),
                      _Info(l.modLabel('caseId'), widget.id),
                      if (widget.uid.isNotEmpty) _Info(l.ahUid, widget.uid),
                      _Info(l.modLabel('reason'), _reason.text.trim()),
                    ],
                  ),
                ),
                if (_error != null)
                  NovaFeedback(
                    error: true,
                    message: standingError(l, _error, saving: true),
                  ),
                AppButton(
                  key: const ValueKey('decision.confirm'),
                  label: l.modLabel('confirm'),
                  variant: decision == 'claim'
                      ? AppButtonVariant.primary
                      : AppButtonVariant.danger,
                  expand: true,
                  loading: _saving,
                  onPressed: enabled ? _confirm : null,
                ),
                AppButton.text(
                  label: l.modLabel('cancel'),
                  expand: true,
                  onPressed: _saving
                      ? null
                      : () => setState(() => _decision = null),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

part of 'backup.dart';

class _KeyDialog extends StatefulWidget {
  const _KeyDialog({
    required this.account,
    required this.value,
    required this.reveal,
  });
  final BackupAccount account;
  final String? value;
  final bool reveal;
  @override
  State<_KeyDialog> createState() => _KeyDialogState();
}

class _KeyDialogState extends State<_KeyDialog> with WidgetsBindingObserver {
  final _field = TextEditingController();
  bool _visible = true;
  bool _invalid = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _field.clear();
    _field.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final shown = state == AppLifecycleState.resumed;
    if (_visible != shown) setState(() => _visible = shown);
  }

  bool get _active =>
      _visible &&
      widget.account.owner == storageOwner &&
      ChatBackup.instance.account?.id == widget.account.id;

  void _submit() {
    if (!_active) return;
    final value = widget.value ?? _field.text.trim();
    if (!RegExp(r'^[a-zA-Z0-9_-]{43}$').hasMatch(value)) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final text = context.appColors.typography;
    return Dialog(
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: AppSurface(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: SingleChildScrollView(
            child: ListenableBuilder(
              listenable: Listenable.merge([NChatSettings.instance, ChatBackup.instance]),
              builder: (context, _) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(loc.nbKey, style: text.subtitle),
                  ),
                  if (_active) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      widget.value == null ? loc.nbEnter : loc.nbKeyHint,
                      style: text.body,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (widget.value case final value?)
                      SelectableText(
                        value,
                        style: text.bodyStrong.copyWith(
                          fontFamily: 'monospace',
                        ),
                      )
                    else
                      AppTextField(
                        controller: _field,
                        label: loc.nbKey,
                        hint: '',
                        obscure: true,
                        maxLength: 48,
                        autofillHints: const [AutofillHints.password],
                        errorText: _invalid ? loc.nbInvalid : null,
                        onSubmitted: (_) => _submit(),
                      ),
                    const SizedBox(height: AppSpacing.lg),
                    if (!widget.reveal)
                      AppButton.primary(
                        expand: true,
                        label: widget.value == null
                            ? loc.nbUnlock
                            : loc.nbSaved,
                        onPressed: _submit,
                      ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  AppButton.text(
                    label: widget.reveal ? loc.sheetClose : loc.ncCancel,
                    expand: true,
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/animeRequestService.dart';
import 'package:kumaanime/core/requests/request_catalog.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/requests/controllers/request_composer.dart';
import 'package:kumaanime/features/requests/widgets/request_availability.dart';
import 'package:kumaanime/features/requests/widgets/request_form_fields.dart';
import 'package:kumaanime/features/requests/widgets/request_shared.dart';
import 'package:kumaanime/features/requests/widgets/request_suggestions.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'androidRequestDetailPage.dart';
import 'requestErrorText.dart';

class AndroidRequestFormPage extends StatefulWidget {
  const AndroidRequestFormPage({
    super.key,
    this.initialCategory,
    this.initialTitle = '',
    this.request,
    this.catalog,
  });

  final RequestCategory? initialCategory;
  final String initialTitle;
  final ContentRequest? request;
  final RequestCatalog? catalog;

  @override
  State<AndroidRequestFormPage> createState() => _AndroidRequestFormPageState();
}

class _AndroidRequestFormPageState extends State<AndroidRequestFormPage> {
  final _form = GlobalKey<FormState>();
  final _focus = {for (final input in RequestInput.values) input: FocusNode()};
  late final RequestComposer _composer;
  bool _openingDuplicate = false;

  bool get _editing => widget.request != null;

  @override
  void initState() {
    super.initState();
    _composer = RequestComposer(
      service: AnimeRequestService.instance,
      original: widget.request,
      initialCategory: widget.initialCategory,
      catalogFor: (category) =>
          widget.catalog ?? requestCatalogOf(context, category),
    );
    final title = widget.initialTitle.trim();
    if (!_editing && RequestLimits.validTitleLength(title)) {
      _composer.field(RequestInput.title).text = title;
      _composer.changeField(RequestInput.title);
    }
  }

  @override
  void dispose() {
    _composer.dispose();
    for (final focus in _focus.values) {
      focus.dispose();
    }
    super.dispose();
  }

  void _pick(RequestSuggestion item, {bool retry = false}) {
    FocusScope.of(context).unfocus();
    _composer.pick(item, retry: retry);
  }

  void _manualEntry() {
    _composer.enterManually();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _composer.expanded) {
        _focus[RequestInput.altTitle]!.requestFocus();
      }
    });
  }

  void _reselect() {
    _focus[RequestInput.title]!.requestFocus();
    _composer.search();
  }

  void _validateAndFocus(RequestInput input) {
    if (input.metadata) _composer.setExpanded(true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _form.currentState!.validate();
      final focus = _focus[input]!;
      focus.requestFocus();
      if (focus.context case final target?) {
        Scrollable.ensureVisible(
          target,
          alignment: .2,
          duration: AppAnimations.disabled(context)
              ? Duration.zero
              : AppAnimations.normal,
        );
      }
    });
  }

  Future<void> _submit() async {
    if (_composer.saving || _composer.enriching) return;
    final loc = AppLocalizations.of(context);
    for (final input in RequestInput.values) {
      final value = _composer.field(input).text;
      if (input.validate(value, _composer.category, loc) != null) {
        _validateAndFocus(input);
        return;
      }
    }
    if (!_composer.currentOwner) {
      AppNotification.error(loc.reqUnavailable);
      return;
    }
    final request = _composer.draft(submit: true);
    final error = _composer.service.validate(request);
    if (error != null) {
      AppNotification.error(requestErrorText(loc, error));
      return;
    }
    FocusScope.of(context).unfocus();
    try {
      final id = await _composer.save(request);
      if (!mounted) return;
      AppNotification.success(
        !_editing
            ? loc.reqSubmitted
            : loc.localeName.startsWith('id')
            ? 'Request diperbarui'
            : 'Request updated',
      );
      Navigator.of(context).pop(id);
    } catch (error) {
      if (mounted) AppNotification.error(requestFailure(loc, error));
    }
  }

  Future<void> _openDuplicate(String id) async {
    if (_openingDuplicate) return;
    final loc = AppLocalizations.of(context);
    setState(() => _openingDuplicate = true);
    try {
      final request = await _composer.service
          .watchRequest(id)
          .first
          .timeout(const Duration(seconds: 10));
      if (!mounted || _composer.duplicate != id || !_composer.currentOwner) {
        return;
      }
      if (request == null) {
        _composer.clearDuplicate();
        AppNotification.error(loc.reqChanged);
        return;
      }
      await AndroidRoutes.push<void>(
        context,
        AndroidRequestDetailPage(request: request),
      );
    } catch (_) {
      if (mounted) AppNotification.error(loc.reqUnavailable);
    } finally {
      if (mounted) setState(() => _openingDuplicate = false);
    }
  }

  Widget _field(RequestInput input) => RequestField(
    key: ValueKey(input),
    field: input,
    controller: _composer.field(input),
    focusNode: _focus[input],
    category: _composer.category,
    onSearch: input == RequestInput.title ? _composer.search : null,
    onChanged: input == RequestInput.title || input.metadata
        ? (_) => _composer.changeField(input)
        : null,
  );

  Widget _lookup(BuildContext context, RequestComposer form, Widget? child) {
    final preview = form.showPreview;
    final checking = form.checkAvailability;
    if (!form.showResults && !preview && !checking) {
      return const SizedBox.shrink();
    }
    final request = preview || checking ? form.draft() : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (form.showResults)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: RequestSuggestions(
              items: form.suggestions,
              loading: form.searching,
              failed: form.searchFailed,
              onPick: _pick,
              onRetry: form.search,
              onManual: _manualEntry,
            ),
          ),
        if (preview)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: RequestSelection(
              request: request!,
              loading: form.enriching,
              onChange: _reselect,
              retry: form.incomplete
                  ? () => _pick(form.picked!, retry: true)
                  : null,
            ),
          ),
        if (checking)
          RequestAvailability(
            request: request!,
            selected: form.picked,
            catalog: form.catalog,
          ),
      ],
    );
  }

  String _releaseLabel(String value, AppLocalizations loc) {
    final episodic = _composer.category.episodic;
    return switch (value) {
      'Airing' =>
        _composer.category.readable ? loc.caPublishing : loc.reqAiringAiring,
      'Finished' => episodic ? loc.reqAiringFinished : loc.reqReleased,
      'Upcoming' => episodic ? loc.reqAiringUpcoming : loc.reqUnreleased,
      _ => value,
    };
  }

  Widget _details(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final (expanded, type, release) = context.select(
      (RequestComposer form) => (form.expanded, form.type, form.release),
    );
    final category = _composer.category;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: expanded,
          child: AppPressable(
            transparentSurface: true,
            focusedBorderColor: colors.accent,
            constraints: const BoxConstraints(
              minHeight: AppSpacing.touchTarget,
            ),
            onTap: () => _composer.setExpanded(!expanded),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${loc.reqDetails} · ${loc.reqOptional}',
                    style: colors.typography.bodyStrong,
                  ),
                ),
                AppIcon(
                  expanded ? AppIcons.arrowUp01 : AppIcons.arrowDown01,
                  color: colors.textSub,
                ),
              ],
            ),
          ),
        ),
        if (expanded) ...[
          if (category == RequestCategory.anime) ...[
            RequestOptions<RequestContentType>(
              label: loc.reqType,
              value: type,
              options: RequestContentType.forCategory(category),
              labelOf: (type) => type.label,
              onChanged: _composer.changeType,
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          _field(RequestInput.altTitle),
          const SizedBox(height: AppSpacing.md),
          RequestFieldPair(
            first: _field(RequestInput.creator),
            second: _field(RequestInput.genre),
          ),
          const SizedBox(height: AppSpacing.md),
          RequestFieldPair(
            first: _field(RequestInput.count),
            second: _field(RequestInput.year),
          ),
          const SizedBox(height: AppSpacing.md),
          RequestOptions<String>(
            label: category.episodic && !category.readable
                ? loc.reqFieldAiring
                : loc.reqReleaseStatus,
            options: {
              if (category.episodic) 'Airing',
              'Finished',
              'Upcoming',
              if (release.isNotEmpty) release,
            },
            value: release,
            labelOf: (value) => _releaseLabel(value, loc),
            onChanged: _composer.toggleRelease,
          ),
          const SizedBox(height: AppSpacing.md),
          _field(RequestInput.poster),
          const SizedBox(height: AppSpacing.md),
          _field(RequestInput.synopsis),
        ],
      ],
    );
  }

  Widget _actions(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final (duplicate, enriching) = context.select(
      (RequestComposer form) => (form.duplicate, form.enriching),
    );
    final saving = _composer.saving;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (duplicate != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              loc.reqDuplicate,
              style: context.appColors.typography.bodySub,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton.secondary(
            expand: true,
            icon: AppIcons.arrowRight01,
            loading: _openingDuplicate,
            label: loc.caOpenRequest,
            onPressed: () => _openDuplicate(duplicate),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        AppButton.primary(
          label: saving
              ? loc.reqSubmitting
              : _editing
              ? loc.epSaveChanges
              : loc.reqSubmit,
          icon: _editing ? AppIcons.checkmarkCircle02 : AppIcons.sent,
          loading: saving,
          expand: true,
          onPressed:
              saving || enriching || _openingDuplicate || duplicate != null
              ? null
              : _submit,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider.value(
    value: _composer,
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final id = loc.localeName.startsWith('id');
    final colors = context.appColors;
    final (category, saving) = context.select(
      (RequestComposer form) => (form.category, form.saving),
    );
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    return PopScope<String>(
      canPop: !saving,
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: FluentAppBar(
          title: !_editing
              ? loc.reqFormTitle
              : id
              ? 'Ubah request'
              : 'Edit request',
        ),
        body: SafeArea(
          top: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Form(
                key: _form,
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    AppSpacing.sm,
                    gutter,
                    AppSpacing.xxxl,
                  ),
                  child: AbsorbPointer(
                    absorbing: saving,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        RequestCategories(
                          value: category,
                          includeAll: false,
                          onChanged: _composer.changeCategory,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        _field(RequestInput.title),
                        Consumer<RequestComposer>(builder: _lookup),
                        Builder(builder: _details),
                        const SizedBox(height: AppSpacing.sm),
                        _field(RequestInput.reason),
                        const SizedBox(height: AppSpacing.sm),
                        _field(RequestInput.notes),
                        const SizedBox(height: AppSpacing.sm),
                        Builder(
                          builder: (context) => RequestOptions<RequestPriority>(
                            label: loc.reqFieldPriority,
                            options: RequestPriority.values,
                            value: context.select(
                              (RequestComposer form) => form.priority,
                            ),
                            labelOf: (p) => requestPriorityLabel(p, loc),
                            onChanged: _composer.changePriority,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Builder(builder: _actions),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

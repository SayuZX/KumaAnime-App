import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/design_system/design_system.dart' show NovaCard;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/standing/repository.dart';
import 'package:kumaanime/features/content/browse/browse.dart'
    show NovaContentDetailPage;
import 'package:kumaanime/features/content/browse/presentation.dart'
    show BrowseStrings, openBrowsePage;
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/requests/requests.dart'
    show AndroidRequestsPage;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'standing.dart';

part 'providers.dart';
part 'repairs.dart';
part 'forms.dart';

String? get _account {
  if (!FirebaseBootstrap.initialized) return null;
  final user = FirebaseAuth.instance.currentUser;
  return user == null || user.isAnonymous ? null : user.uid;
}

String _failure(AppLocalizations loc, Object error) => switch (error) {
  ContentFailure(code: 'permission-denied' || 'unauthenticated') =>
    loc.reqDenied,
  ContentFailure(code: 'aborted' || 'failed-precondition') => loc.caConflict,
  ContentFailure(code: 'resource-exhausted') => loc.reqCooldown,
  ContentFailure(code: 'invalid-argument') => loc.caInvalid,
  _ => loc.caFailed,
};

String _date(BuildContext context, Object? value) {
  final at = switch (value) {
    int ms when ms > 0 => DateTime.fromMillisecondsSinceEpoch(ms),
    String iso => DateTime.tryParse(iso)?.toLocal(),
    _ => null,
  };
  if (at == null) return AppLocalizations.of(context).caNever;
  final material = MaterialLocalizations.of(context);
  final time = material.formatTimeOfDay(
    TimeOfDay.fromDateTime(at),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '${material.formatShortDate(at)} · $time';
}

List<ContentData> _rows(ContentData data, String key) =>
    (data[key] as List).cast<ContentData>();

class NovaContentAdminPage extends StatelessWidget {
  const NovaContentAdminPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (!FirebaseBootstrap.initialized) return const _Denied();
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      initialData: FirebaseAuth.instance.currentUser,
      builder: (context, snapshot) {
        final user = snapshot.data;
        if (user == null || user.isAnonymous) return const _Denied();
        return _Dashboard(key: ValueKey(user.uid), owner: user.uid);
      },
    );
  }
}

class _Denied extends StatelessWidget {
  const _Denied();

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: loc.caDashboard),
      body: Center(
        child: Text(loc.caPermission, style: context.appColors.typography.body),
      ),
    );
  }
}

enum _View { providers, logs, repairs, rules }

class _Dashboard extends StatefulWidget {
  const _Dashboard({super.key, required this.owner});
  final String owner;

  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> with WidgetsBindingObserver {
  _View _view = _View.providers;
  bool _allowed = false;
  bool _busy = false;
  String _status = 'open';
  Object? _error;
  ContentData? _cursor;
  final _items = <ContentData>[];
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<ContentData> _command(String action, [ContentData data = const {}]) =>
      ContentRepository.instance.command(action, {
        ...data,
        'account': widget.owner,
      });

  Future<void> _load({bool more = false}) async {
    final generation = ++_generation;
    final view = _view;
    setState(() {
      _error = null;
      _busy = true;
      if (!more) {
        _items.clear();
        _cursor = null;
      }
    });
    try {
      final action = switch (view) {
        _View.providers || _View.logs => 'admin.providers',
        _View.repairs => 'admin.queue',
        _View.rules => 'admin.rules',
      };
      final data = await _command(action, {
        if (view == _View.repairs) 'status': _status,
        if (more) 'cursor': _cursor,
      });
      if (!mounted || generation != _generation || widget.owner != _account)
        return;
      if (action == 'admin.providers' && data['canManage'] != true) {
        throw const ContentFailure('permission-denied');
      }
      final values = _rows(
        data,
        action == 'admin.providers' ? view.name : 'items',
      );
      _allowed = true;
      _items.addAll(values);
      _cursor = data['cursor'] as ContentData?;
    } on Exception catch (error) {
      if (!mounted || generation != _generation) return;
      if (error case ContentFailure(
        code: 'permission-denied' || 'unauthenticated',
      )) {
        _allowed = false;
        _items.clear();
        _cursor = null;
      }
      _error = error;
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  Future<void> _edit(_FormMode mode, ContentData row) async {
    final changed = await _form(context, mode, row, widget.owner);
    if (mounted && changed) await _load();
  }

  Future<void> _inspect([String? id, String? duplicateOf]) async {
    final loc = AppLocalizations.of(context);
    final value =
        id ??
        (await AppDialog.input(
          context,
          title: loc.caContentId,
          hint: loc.caIdHint,
          confirmLabel: loc.caInspect,
        ))?.trim();
    if (value == null || value.isEmpty || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      final response = await _command('admin.scan', {'contentId': value});
      if (!mounted || widget.owner != _account) return;
      final rule = response['rule'] as ContentData;
      await _edit(_FormMode.rule, {
        ...rule,
        if (duplicateOf != null) 'suggestedDuplicate': duplicateOf,
      });
    } on ContentFailure catch (error) {
      if (mounted) AppNotification.error(_failure(loc, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _operate(String action, ContentData row) async {
    if (_busy) return;
    final loc = AppLocalizations.of(context);
    if (action == 'admin.clear' &&
        !await AppDialog.confirm(
          context,
          title: loc.caClear,
          body: loc.caClearConfirm(row['name']),
          confirmLabel: loc.caClear,
          danger: true,
        ))
      return;
    if (!mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await _command(action, {'provider': row['id']});
      if (!mounted) return;
      AppNotification.success(
        action == 'admin.clear' ? loc.caCleared : loc.caSyncSent,
      );
    } on ContentFailure catch (error) {
      if (mounted) AppNotification.error(_failure(loc, error));
    }
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: FluentAppBar(
        title: loc.caDashboard,
        actions: [
          if (_allowed)
            AppIconButton(
              icon: AppIcons.shieldUser,
              tooltip: loc.ncStanding,
              onPressed: () => openBrowsePage(
                context,
                StandingAdminPage(repository: StandingRepository.member(widget.owner)),
              ),
            ),
          if (_allowed)
            AppIconButton(
              icon: AppIcons.checkList,
              tooltip: loc.reqAdmin,
              onPressed: () => openBrowsePage(
                context,
                const AndroidRequestsPage(review: true),
              ),
            ),
          AppIconButton(
            icon: AppIcons.refresh,
            tooltip: loc.caRefresh,
            onPressed: _busy ? null : _load,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_allowed) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                    ),
                    child: Row(
                      children: [
                        for (final entry in {
                          _View.providers: loc.caProviders,
                          _View.logs: loc.caLogs,
                          _View.repairs: loc.caRepairs,
                          _View.rules: loc.caRules,
                        }.entries)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              end: AppSpacing.sm,
                            ),
                            child: FluentChip(
                              label: entry.value,
                              selected: _view == entry.key,
                              onTap: () {
                                if (_view == entry.key) return;
                                _view = entry.key;
                                _load();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                if (_busy)
                  const Center(child: AppLoading(size: AppSpacing.xxxl)),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      key: ValueKey((_view, _status)),
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(AppSpacing.md),
                      itemCount: _items.length + 2,
                      itemBuilder: (context, index) {
                        if (index == 0) return _tools(loc);
                        if (index > _items.length) return _footer(loc);
                        final row = _items[index - 1];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.md),
                          child: switch (_view) {
                            _View.providers => _Provider(
                              row: row,
                              busy: _busy,
                              edit: () => _edit(_FormMode.provider, row),
                              operate: (action) => _operate(action, row),
                            ),
                            _View.logs => _SyncLog(row: row),
                            _View.repairs => _Report(
                              row: row,
                              review: () => _edit(_FormMode.review, row),
                              moderate: () => _inspect(
                                row['contentId'],
                                row['duplicateOf'],
                              ),
                            ),
                            _View.rules => _Rule(
                              row: row,
                              edit: () => _edit(_FormMode.rule, row),
                            ),
                          },
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tools(AppLocalizations loc) {
    if (!_allowed) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: switch (_view) {
        _View.repairs => AppDropdown<String>(
          label: loc.caQueueStatus,
          value: _status,
          options: _states,
          labelOf: (value) => _stateLabel(loc, value),
          onChanged: (status) {
            _status = status;
            _load();
          },
        ),
        _View.rules => AppButton.secondary(
          label: loc.caInspect,
          icon: AppIcons.edit02,
          onPressed: _busy ? null : () => _inspect(),
        ),
        _ => const SizedBox.shrink(),
      },
    );
  }

  Widget _footer(AppLocalizations loc) {
    if (_busy) return const SizedBox.shrink();
    if (_error != null) {
      return Column(
        children: [
          Text(
            _failure(loc, _error!),
            style: context.appColors.typography.body,
          ),
          AppButton.secondary(
            label: loc.retry,
            onPressed: () => _load(more: _cursor != null),
          ),
        ],
      );
    }
    if (_cursor != null)
      return AppButton.secondary(
        label: loc.reqNextPage,
        onPressed: () => _load(more: true),
      );
    if (_items.isNotEmpty) return const SizedBox.shrink();
    return Text(
      switch (_view) {
        _View.providers => loc.caNoProviders,
        _View.logs => loc.caNoLogs,
        _View.repairs => loc.caNoReports,
        _View.rules => loc.caNoRules,
      },
      style: context.appColors.typography.bodySub,
      textAlign: TextAlign.center,
    );
  }
}

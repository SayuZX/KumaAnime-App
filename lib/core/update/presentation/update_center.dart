import 'dart:async';
import 'dart:convert' show LineSplitter;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/update/update.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

part 'changelog.dart';
part 'module_card.dart';
part 'patch.dart';
part 'prompts.dart';
part 'resource_manager.dart';
part 'strings.dart';

Future<T?> _push<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(
      AppAnimations.disabled(context)
          ? PageRouteBuilder<T>(
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              pageBuilder: (_, _, _) => page,
            )
          : MaterialPageRoute<T>(builder: (_) => page),
    );

Future<void> openUpdateCenter(BuildContext context, {bool changelog = false}) =>
    _push<void>(
      context,
      UpdateCenterPage._(changelog ? _Section.changelog : _Section.overview),
    );

Future<bool> ensureWorldResources(BuildContext context) async {
  final updates = UpdateController.instance;
  await updates.initialize();
  if (!context.mounted) return false;
  if (updates.worldReady && !updates.mandatory) return true;
  final enter = await _push<bool>(
    context,
    const UpdateCenterPage._(_Section.world, enterWorld: true),
  );
  return enter == true && updates.worldReady && !updates.mandatory;
}

enum _Section {
  overview,
  world,
  installed,
  resources,
  available,
  downloads,
  changelog,
  history,
  preferences;

  String title(AppLocalizations l) => switch (this) {
    overview => l.updateCenter,
    world => 'Nova World',
    installed => l.updateInstalled,
    resources => l.updateResources,
    available => l.updateAvailable,
    downloads => l.nstoreTransfers,
    changelog => l.updateHighlights,
    history => l.updateHistory,
    preferences => l.updatePreferences,
  };
}

extension UpdateIndicators on UpdateController {
  bool get hasPendingUpdates => modules.any((m) => m._pending);
}

extension on ModuleState {
  bool get _world => id == 'world' || id.startsWith('world.');
  bool get _installed => id == 'core' || installedVersion != null;
  bool get _pending =>
      _installed &&
      (status == UpdateStatus.available ||
          status == UpdateStatus.restartRequired ||
          status == UpdateStatus.failed);
  bool get _transferring => switch (status) {
    UpdateStatus.queued ||
    UpdateStatus.downloading ||
    UpdateStatus.verifying ||
    UpdateStatus.installing => true,
    _ => false,
  };
  bool get _inQueue =>
      _transferring ||
      status == UpdateStatus.paused ||
      status == UpdateStatus.failed ||
      status == UpdateStatus.restartRequired;
}

class UpdateCenterPage extends StatefulWidget {
  const UpdateCenterPage({super.key, bool worldOnly = false, this.controller})
    : _section = worldOnly ? _Section.world : _Section.overview,
      enterWorld = false;

  const UpdateCenterPage._(
    this._section, {
    this.controller,
    this.enterWorld = false,
  });

  final UpdateController? controller;
  final _Section _section;
  final bool enterWorld;

  @override
  State<UpdateCenterPage> createState() => _UpdateCenterPageState();
}

class _UpdateCenterPageState extends State<UpdateCenterPage> {
  late final updates = widget.controller ?? UpdateController.instance;
  late final initialized = updates.initialize();

  @override
  void initState() {
    super.initState();
    initialized.then((_) {
      if (!mounted) return;
      final section = widget._section;
      if (section == _Section.overview ||
          section == _Section.world ||
          section == _Section.resources ||
          section == _Section.changelog) {
        unawaited(updates.refreshStorage());
        if (!updates.checking &&
            (updates.lastChecked == null ||
                (section == _Section.world &&
                    !updates.modules.any((m) => m._world)))) {
          unawaited(updates.check());
        }
      }
    });
  }

  Future<void> _open(_Section section) =>
      _push<void>(context, UpdateCenterPage._(section, controller: updates));

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: initialized,
    builder: (context, state) {
      if (state.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: AppLoading()));
      }
      return ListenableBuilder(
        listenable: updates,
        builder: (context, _) {
          if (updates.mandatory) return _MandatoryPage(updates);
          final l = AppLocalizations.of(context);
          final section = widget._section;
          final children = switch (section) {
            _Section.overview => _overview(l),
            _Section.world => _world(
              context,
              updates,
              enter: widget.enterWorld,
            ),
            _Section.installed => _packs(l, installed: true),
            _Section.resources => _packs(l, installed: false),
            _Section.available => _available(l),
            _Section.downloads => _queue(l),
            _Section.changelog => _changelog(l, updates),
            _Section.history => _history(l, updates),
            _Section.preferences => _preferences(
              context,
              updates,
              storage: () => _open(_Section.resources),
            ),
          };
          return _Page(
            title: section.title(l),
            actions: [
              if (section != _Section.preferences &&
                  section != _Section.history)
                AppIconButton(
                  icon: AppIcons.slidersHorizontal,
                  tooltip: l.updatePreferences,
                  onPressed: () => _open(_Section.preferences),
                ),
            ],
            children: [
              if (updates.error case final error?
                  when error != updates.core.error ||
                      !const {
                        _Section.overview,
                        _Section.available,
                        _Section.downloads,
                      }.contains(section))
                _Failure(
                  l.updateError(error),
                  retry: updates.checking ? null : updates.check,
                ),
              ...children,
            ],
          );
        },
      );
    },
  );

  Widget _link(_Section section, Object icon, {String? detail}) =>
      FluentNavTile(
        icon: icon,
        title: section.title(AppLocalizations.of(context)),
        description: detail,
        onTap: () => _open(section),
      );

  List<Widget> _overview(AppLocalizations l) {
    final modules = updates.modules;
    final pending = modules.where((m) => m._pending).length;
    final pendingBytes = updates.pendingBytes;
    final queued = modules.where((m) => m._inQueue).length;
    final installed = modules
        .where((m) => m.id != 'core' && m._installed)
        .length;
    final world = modules.where((m) => m.id == 'world').firstOrNull;
    final checked = updates.lastChecked;
    return [
      _ModuleCard(updates, updates.core, summary: true),
      Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: Text(
          checked == null
              ? l.updateNever
              : '${l.updateChecked}: ${_date(context, checked, time: true)}',
          textAlign: TextAlign.center,
          style: context.appColors.typography.caption,
        ),
      ),
      if (pending > 0) ...[
        const SizedBox(height: AppSpacing.lg),
        _Group([
          FluentNavTile(
            icon: AppIcons.layers01,
            title: '${l.updateAvailable} · $pending',
            description: pendingBytes > 0
                ? '${l.updateSize}: ${l._bytes(pendingBytes)}'
                : null,
            onTap: () => _open(_Section.available),
          ),
          _UpdateAll(updates),
        ]),
      ],
      if (queued > 0) ...[
        const SizedBox(height: AppSpacing.md),
        _Group([
          _link(
            _Section.downloads,
            AppIcons.download01,
            detail:
                '$queued · ${l._stage(modules.firstWhere((m) => m._inQueue))}',
          ),
        ]),
      ],
      const SizedBox(height: AppSpacing.lg),
      _Group([
        if (updates.canImportPatch) _ImportPatch(updates),
        _link(_Section.history, AppIcons.workHistory),
        _ClearCache(updates),
      ]),
      _Heading(l.updatePacks),
      _Group([
        _link(
          _Section.world,
          AppIcons.gameController03,
          detail: [
            if (world?.installedVersion case final version?) version,
            if (world != null && (world._pending || world._inQueue))
              l.updateState(world.status)
            else if (updates.worldReady)
              l.updateWorldReady
            else
              l.updateWorldHint,
          ].join(' · '),
        ),
        _link(
          _Section.installed,
          AppIcons.layers01,
          detail: '$installed · ${l._bytes(updates.storageBytes)}',
        ),
        _link(
          _Section.resources,
          AppIcons.hdd,
          detail: _free(l, updates.availableStorage),
        ),
        if (pending == 0) _link(_Section.available, AppIcons.refresh),
        if (queued == 0) _link(_Section.downloads, AppIcons.download01),
      ]),
      const SizedBox(height: AppSpacing.lg),
      _Group([
        _link(_Section.changelog, AppIcons.sparkles),
        _link(
          _Section.preferences,
          AppIcons.slidersHorizontal,
          detail: l.updateChannelName(updates.preferences.channel),
        ),
      ]),
    ];
  }

  List<Widget> _packs(AppLocalizations l, {required bool installed}) {
    final packs = updates.modules.where(
      (m) => m.id != 'core' && (!installed || m._installed),
    );
    return [
      _Storage(updates),
      if (packs.isEmpty)
        _Empty(
          updates.checking
              ? l.updChecking
              : installed
              ? l.updateEmpty
              : l.updateNoPacks,
        ),
      for (final pack in packs) _ModuleCard(updates, pack),
      if (!installed) _Check(updates),
    ];
  }

  List<Widget> _available(AppLocalizations l) {
    final pending = updates.modules.where((m) => m._pending);
    return [
      if (pending.isNotEmpty) ...[
        _UpdateAll(updates),
        for (final module in pending) _ModuleCard(updates, module),
      ] else if (updates.error == null)
        _Empty(
          updates.checking
              ? l.updChecking
              : updates.lastChecked == null
              ? l.updateNever
              : l.updateState(UpdateStatus.current),
        ),
      _Check(updates),
    ];
  }

  List<Widget> _queue(AppLocalizations l) {
    final queue = updates.modules.where((m) => m._inQueue);
    return [
      if (queue.isEmpty) _Empty(l.nstoreNoTransfers),
      for (final module in queue) _ModuleCard(updates, module),
    ];
  }
}

class _Page extends StatelessWidget {
  const _Page({
    required this.title,
    required this.children,
    this.actions = const [],
    this.back = true,
  });
  final String title;
  final List<Widget> children, actions;
  final bool back;

  @override
  Widget build(BuildContext context) {
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: title, actions: actions, showBack: back),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 752),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                gutter,
                AppSpacing.sm,
                gutter,
                AppSpacing.xxxl,
              ),
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.children);
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => FluentTileGroup(
    margin: EdgeInsets.zero,
    dividerIndent: AppSpacing.lg,
    children: children,
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => FluentSectionHeader(
    title: title,
    padding: const EdgeInsets.only(
      top: AppSpacing.sectionGap,
      bottom: AppSpacing.sm,
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxxl),
    child: Text(
      message,
      textAlign: TextAlign.center,
      style: context.appColors.typography.bodySub,
    ),
  );
}

class _Failure extends StatelessWidget {
  const _Failure(this.message, {this.retry});
  final String message;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: AppCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      color: context.appColors.dangerSoft,
      child: FluentTile(
        icon: AppIcons.alertCircle,
        iconColor: context.appColors.danger,
        title: message,
        trailing: retry == null
            ? null
            : AppIconButton(
                tooltip: AppLocalizations.of(context).retry,
                icon: AppIcons.refresh,
                onPressed: retry,
              ),
      ),
    ),
  );
}

String _date(BuildContext context, DateTime date, {bool time = false}) {
  final format = MaterialLocalizations.of(context);
  final local = date.toLocal();
  final day = format.formatShortDate(local);
  if (!time) return day;
  final clock = format.formatTimeOfDay(
    TimeOfDay.fromDateTime(local),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '$day, $clock';
}

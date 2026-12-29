import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

/// Composer behind the attach menu's Checklist slot: a title plus the tasks
/// everyone in the chat can tick off once it is sent.
class AndroidChecklistComposerPage extends StatefulWidget {
  const AndroidChecklistComposerPage({super.key});

  static Future<NChatChecklistData?> open(BuildContext context) {
    return Navigator.of(context).push<NChatChecklistData>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const AndroidChecklistComposerPage(),
      ),
    );
  }

  @override
  State<AndroidChecklistComposerPage> createState() =>
      _AndroidChecklistComposerPageState();
}

class _AndroidChecklistComposerPageState
    extends State<AndroidChecklistComposerPage> {
  static const int _maxTasks = 30;

  final _title = TextEditingController();
  final List<TextEditingController> _tasks = [TextEditingController()];
  bool _othersCanMark = true;

  @override
  void dispose() {
    _title.dispose();
    for (final task in _tasks) {
      task.dispose();
    }
    super.dispose();
  }

  List<String> get _filledTasks => _tasks
      .map((c) => c.text.trim())
      .where((value) => value.isNotEmpty)
      .toList();

  bool get _canCreate => _filledTasks.isNotEmpty;

  void _addTask() {
    if (_tasks.length >= _maxTasks) return;
    setState(() => _tasks.add(TextEditingController()));
  }

  void _removeTask(int index) {
    if (_tasks.length <= 1) return;
    setState(() => _tasks.removeAt(index).dispose());
  }

  void _submit() {
    final loc = AppLocalizations.of(context);
    final tasks = _filledTasks;
    if (tasks.isEmpty) {
      AppNotification.warning(loc.ncChecklistNeedTask);
      return;
    }
    final stamp = DateTime.now().millisecondsSinceEpoch;
    Navigator.of(context).pop(
      NChatChecklistData(
        title: _title.text.trim(),
        othersCanMark: _othersCanMark,
        tasks: [
          for (var i = 0; i < tasks.length; i++)
            NChatChecklistTask(id: 't${stamp}_$i', text: tasks[i]),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: palette.background,
      appBar: FluentAppBar(
        title: loc.ncChecklistNew,
        actions: [
          TextButton(
            onPressed: _canCreate ? _submit : null,
            child: Text(
              loc.ncPollCreate,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: _canCreate
                    ? NChatTokens.accent
                    : palette.textSub.withValues(alpha: 0.5),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.lg,
          MediaQuery.paddingOf(context).bottom + AppSpacing.xxl,
        ),
        children: [
          FluentOverline(loc.ncChecklistTitleLabel,
              padding: const EdgeInsets.only(bottom: AppSpacing.sm)),
          AppTextField(
            controller: _title,
            hint: loc.ncChecklistTitleHint,
            maxLength: 120,
            autofocus: true,
          ),
          FluentOverline(loc.ncChecklistTasksLabel,
              padding: const EdgeInsets.only(
                  top: AppSpacing.lg, bottom: AppSpacing.sm)),
          for (var i = 0; i < _tasks.length; i++) _taskRow(loc, i),
          if (_tasks.length < _maxTasks)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: AppButton.subtle(
                label: loc.ncChecklistAddTask,
                icon: AppIcons.add01,
                expand: true,
                onPressed: _addTask,
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          FluentTileGroup(
            margin: EdgeInsets.zero,
            children: [
              FluentSwitchTile(
                icon: AppIcons.userGroup,
                title: loc.ncChecklistOthers,
                description: loc.ncChecklistOthersHint,
                value: _othersCanMark,
                onChanged: (v) => setState(() => _othersCanMark = v),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _taskRow(AppLocalizations loc, int index) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppTokens.strokeStrong, width: 2),
              ),
            ),
          ),
          Expanded(
            child: AppTextField(
              controller: _tasks[index],
              hint: loc.ncChecklistTaskHint('${index + 1}'),
              maxLength: 140,
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (_tasks.length > 1)
            IconButton(
              tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
              onPressed: () => _removeTask(index),
              icon: AppIcon(
                AppIcons.cancel01,
                size: AppIconSize.inline,
                color: AppTokens.textSub,
              ),
            ),
        ],
      ),
    );
  }
}

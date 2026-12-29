import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

/// Telegram's poll composer: a question, up to ten options and the three
/// switches that decide how the poll behaves once it is out there.
class AndroidPollComposerPage extends StatefulWidget {
  const AndroidPollComposerPage({super.key});

  static Future<NChatPollData?> open(BuildContext context) {
    return Navigator.of(context).push<NChatPollData>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const AndroidPollComposerPage(),
      ),
    );
  }

  @override
  State<AndroidPollComposerPage> createState() =>
      _AndroidPollComposerPageState();
}

class _AndroidPollComposerPageState extends State<AndroidPollComposerPage> {
  static const int _maxOptions = 10;

  final _question = TextEditingController();
  final List<TextEditingController> _options = [
    TextEditingController(),
    TextEditingController(),
  ];

  bool _anonymous = true;
  bool _multiple = false;
  bool _quiz = false;
  int _correct = -1;

  @override
  void dispose() {
    _question.dispose();
    for (final option in _options) {
      option.dispose();
    }
    super.dispose();
  }

  /// Kept as (original row index, text) so the quiz answer survives blank
  /// rows being dropped on submit.
  List<(int, String)> get _filledOptions {
    final out = <(int, String)>[];
    for (var i = 0; i < _options.length; i++) {
      final text = _options[i].text.trim();
      if (text.isNotEmpty) out.add((i, text));
    }
    return out;
  }

  bool get _canCreate =>
      _question.text.trim().isNotEmpty &&
      _filledOptions.length >= 2 &&
      (!_quiz || _filledOptions.any((e) => e.$1 == _correct));

  void _addOption() {
    if (_options.length >= _maxOptions) return;
    setState(() => _options.add(TextEditingController()));
  }

  void _removeOption(int index) {
    if (_options.length <= 2) return;
    setState(() {
      _options.removeAt(index).dispose();
      if (_correct == index) {
        _correct = -1;
      } else if (_correct > index) {
        _correct--;
      }
    });
  }

  void _submit() {
    final loc = AppLocalizations.of(context);
    final question = _question.text.trim();
    if (question.isEmpty) {
      AppNotification.warning(loc.ncPollNeedQuestion);
      return;
    }
    final entries = _filledOptions;
    if (entries.length < 2) {
      AppNotification.warning(loc.ncPollNeedOptions);
      return;
    }
    final correct = entries.indexWhere((e) => e.$1 == _correct);
    if (_quiz && correct < 0) {
      AppNotification.warning(loc.ncPollNeedCorrect);
      return;
    }
    Navigator.of(context).pop(
      NChatPollData(
        question: question,
        options: entries.map((e) => e.$2).toList(),
        multiple: _quiz ? false : _multiple,
        anonymous: _anonymous,
        quiz: _quiz,
        correct: _quiz ? correct : -1,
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
        title: loc.ncPollNew,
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
          FluentOverline(loc.ncPollQuestionLabel,
              padding: const EdgeInsets.only(bottom: AppSpacing.sm)),
          AppTextField(
            controller: _question,
            hint: loc.ncPollQuestionHint,
            maxLines: 3,
            maxLength: 255,
            autofocus: true,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.lg),
          FluentOverline(loc.ncPollOptionsLabel,
              padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.sm)),
          for (var i = 0; i < _options.length; i++) _optionRow(loc, i),
          if (_options.length < _maxOptions)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: AppButton.subtle(
                label: loc.ncPollAddOption,
                icon: AppIcons.add01,
                expand: true,
                onPressed: _addOption,
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          FluentTileGroup(
            margin: EdgeInsets.zero,
            children: [
              FluentSwitchTile(
                icon: AppIcons.userQuestion01,
                title: loc.ncPollAnonymous,
                value: _anonymous,
                onChanged: (v) => setState(() => _anonymous = v),
              ),
              FluentSwitchTile(
                icon: AppIcons.checkList,
                title: loc.ncPollMultiple,
                value: _multiple,
                onChanged: _quiz ? null : (v) => setState(() => _multiple = v),
              ),
              FluentSwitchTile(
                icon: AppIcons.star,
                title: loc.ncPollQuiz,
                description: _quiz ? loc.ncPollQuizHint : null,
                value: _quiz,
                onChanged: (v) => setState(() {
                  _quiz = v;
                  if (v) _multiple = false;
                  if (!v) _correct = -1;
                }),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _optionRow(AppLocalizations loc, int index) {
    final marked = _quiz && _correct == index;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (_quiz)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: Semantics(
                button: true,
                selected: marked,
                label: loc.ncPollNeedCorrect,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _correct = marked ? -1 : index);
                  },
                  child: AnimatedContainer(
                    duration: AppAnimations.fast,
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: marked ? NChatTokens.accent : Colors.transparent,
                      border: Border.all(
                        color: marked
                            ? NChatTokens.accent
                            : AppTokens.strokeStrong,
                        width: 2,
                      ),
                    ),
                    child: marked
                        ? Icon(
                            Icons.check_rounded,
                            size: 15,
                            color: NChatTokens.onAccent,
                          )
                        : null,
                  ),
                ),
              ),
            ),
          Expanded(
            child: AppTextField(
              controller: _options[index],
              hint: loc.ncPollOptionHint('${index + 1}'),
              maxLength: 100,
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (_options.length > 2)
            IconButton(
              tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
              onPressed: () => _removeOption(index),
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

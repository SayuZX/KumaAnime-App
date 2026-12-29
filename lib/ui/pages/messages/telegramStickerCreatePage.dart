import 'dart:io';

import 'package:kumaanime/core/ui/ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/telegramStickerPublisher.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

class TelegramStickerCreatePage extends StatefulWidget {
  const TelegramStickerCreatePage({super.key});

  @override
  State<TelegramStickerCreatePage> createState() =>
      _TelegramStickerCreatePageState();
}

class _TelegramStickerCreatePageState extends State<TelegramStickerCreatePage> {
  final _nameCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  final _userIdCtrl = TextEditingController();
  final _emojiCtrl = TextEditingController(text: '😺');

  StickerFormat _format = StickerFormat.staticPng;
  List<InputStickerFile> _files = [];
  bool _publishing = false;
  String? _resultLink;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _titleCtrl.dispose();
    _userIdCtrl.dispose();
    _emojiCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFiles() async {
    final res = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: _format == StickerFormat.animatedTgs
          ? ['tgs']
          : _format == StickerFormat.videoWebm
              ? ['webm']
              : ['png', 'webp', 'jpg', 'jpeg'],
    );
    if (!mounted || res.isEmpty) return;
    final list = res
        .where((f) => f.path != null)
        .map((f) => InputStickerFile(
              file: File(f.path!),
              emoji: _emojiCtrl.text.trim().isEmpty
                  ? '😺'
                  : _emojiCtrl.text.trim().split(RegExp(r'\s+')).first,
              format: _format,
            ))
        .toList();
    if (list.length > 120) {
      setState(() => _error = 'Max 120 stickers (picked ${list.length})');
      return;
    }
    setState(() {
      _files = list;
      _error = null;
      _resultLink = null;
    });
  }

  Future<void> _publish() async {
    if (_publishing || !TelegramStickerPublisher.instance.enabled) return;
    final uid = int.tryParse(_userIdCtrl.text.trim()) ?? 0;
    if (uid == 0) {
      setState(() => _error = 'User ID required — chat /start to bot first');
      return;
    }
    if (_files.isEmpty) {
      setState(() => _error = 'Pick sticker files first');
      return;
    }
    if (_nameCtrl.text.trim().length < 3) {
      setState(() =>
          _error = 'Pack short name min 3 chars (e.g. nova_halloween_2026)');
      return;
    }
    setState(() {
      _publishing = true;
      _error = null;
      _resultLink = null;
    });
    final res = await TelegramStickerPublisher.instance.createPack(
      userId: uid,
      packName: _nameCtrl.text.trim(),
      title: _titleCtrl.text.trim().isEmpty
          ? _nameCtrl.text.trim()
          : _titleCtrl.text.trim(),
      stickers: _files,
      packFormat: _format,
    );
    if (!mounted) return;
    setState(() {
      _publishing = false;
      if (res.ok) {
        _resultLink =
            res.shareUrl ?? 'https://t.me/addstickers/${res.packName}';
        _error = res.error;
      } else {
        _error = res.error ?? 'unknown error';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final enabled = TelegramStickerPublisher.instance.enabled;
    final fileType = switch (_format) {
      StickerFormat.staticPng => 'PNG/WEBP',
      StickerFormat.videoWebm => 'WEBM',
      StickerFormat.animatedTgs => 'TGS',
    };
    return Scaffold(
      backgroundColor: palette.background,
      appBar: FluentAppBar(title: 'Telegram · ${loc.msgTabStickers}'),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                AppSurface(
                  border: false,
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Create a Telegram pack', style: palette.typography.subtitle),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Send /start to the bot first. The Bot API publishes the pack directly to '
                        't.me/addstickers/<name>_by_<botusername>.',
                        style: palette.typography.bodySub,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'One side must be 512px. PNG/WEBP <512KB · TGS <64KB · WEBM <2MB',
                        style: palette.typography.caption,
                      ),
                    ],
                  ),
                ),
                if (!enabled)
                  AppSurface(
                    margin: const EdgeInsets.only(top: AppSpacing.md),
                    padding: const EdgeInsets.all(AppSpacing.md),
                    color: palette.warningSoft,
                    border: false,
                    child: Text(loc.msgStickerPackDisabled, style: palette.typography.body),
                  ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  controller: _userIdCtrl,
                  enabled: !_publishing,
                  keyboardType: TextInputType.number,
                  prefixIcon: AppIcons.userCircle,
                  label: 'Owner Telegram userId *',
                  hint: '123456789 (from @userinfobot)',
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _nameCtrl,
                  enabled: !_publishing,
                  label: 'Pack short name *',
                  hint: 'nova_halloween_2026',
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _titleCtrl,
                  enabled: !_publishing,
                  label: 'Pack title',
                  hint: 'Nova Halloween 2026',
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _emojiCtrl,
                  enabled: !_publishing,
                  label: 'Emoji per sticker',
                  hint: loc.msgTabEmoji,
                  prefixIcon: AppIcons.smile,
                ),
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<StickerFormat>(
                  initialValue: _format,
                  isExpanded: true,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: palette.layer,
                    prefixIcon: const AppIcon(AppIcons.stickyNote02),
                  ),
                  items: const [
                    DropdownMenuItem(value: StickerFormat.staticPng, child: Text('Static · PNG/WEBP')),
                    DropdownMenuItem(value: StickerFormat.videoWebm, child: Text('Video · WEBM')),
                    DropdownMenuItem(value: StickerFormat.animatedTgs, child: Text('Animated · TGS')),
                  ],
                  onChanged: _publishing ? null : (v) {
                    if (v == null || v == _format) return;
                    setState(() {
                      _format = v;
                      _files = [];
                      _error = null;
                      _resultLink = null;
                    });
                  },
                ),
                const SizedBox(height: AppSpacing.lg),
                AppButton.secondary(
                  onPressed: _publishing ? null : _pickFiles,
                  icon: AppIcons.folder01,
                  expand: true,
                  label: _files.isEmpty
                      ? 'Pick sticker files ($fileType)'
                      : '${_files.length} files selected — tap to re-pick',
                ),
            if (_files.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _files
                    .take(24)
                    .map((f) => Chip(
                        label: Text(
                            f.file.path.split(Platform.pathSeparator).last,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: palette.typography.caption)))
                    .toList(),
              ),
              if (_files.length > 24)
                Text('+ ${_files.length - 24} more...',
                    style: palette.typography.caption),
            ],
            const SizedBox(height: AppSpacing.lg),
            AppButton.primary(
              icon: AppIcons.cloudSavingDone01,
              loading: _publishing,
              onPressed: !enabled || _publishing ? null : _publish,
              expand: true,
              label: _publishing ? loc.ncUploadingEllipsis : loc.msgStickerCreatePack,
            ),
            if (_error != null || _resultLink != null)
              Semantics(
                liveRegion: true,
                child: AppSurface(
                  margin: const EdgeInsets.only(top: AppSpacing.md),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  border: false,
                  color: _resultLink == null ? palette.warningSoft : palette.successSoft,
                  child: SelectableText(
                    _resultLink ?? _error!,
                    style: palette.typography.body,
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
}

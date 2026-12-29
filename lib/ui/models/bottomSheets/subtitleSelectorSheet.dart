import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/controllers/subtitle_controller.dart';
import 'package:kumaanime/services/subtitleLabels.dart';
import 'package:kumaanime/ui/pages/settingPages/subtitle.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

class SubtitleSelectorSheet extends StatefulWidget {
  final SubtitleController controller;
  final PlayerProvider playerProvider;
  final VoidCallback onSettingsChanged;
  final Map<String, String>? headers;
  final int episodeNumber;

  const SubtitleSelectorSheet({
    super.key,
    required this.controller,
    required this.playerProvider,
    required this.onSettingsChanged,
    this.headers,
    this.episodeNumber = 0,
  });

  @override
  State<SubtitleSelectorSheet> createState() => _SubtitleSelectorSheetState();
}

class _SubtitleSelectorSheetState extends State<SubtitleSelectorSheet> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _submitSearch() {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;
    widget.controller.manualSearch(query, widget.episodeNumber);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final theme = Theme.of(context);
    final controller = widget.controller;
    final textStyle = theme.textTheme.bodyLarge?.copyWith(
      color: palette.text,
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      decoration: BoxDecoration(
        color: palette.sheet,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  AppLocalizations.of(context).subSelectorTitle,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: palette.text,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  onPressed: () {
                    Navigator.of(context)
                        .push(
                          MaterialPageRoute(
                            builder: (ctx) =>
                                const SubtitleSettingPage(fromWatchPage: true),
                          ),
                        )
                        .then((_) {
                          if (mounted) widget.onSettingsChanged();
                        });
                  },
                  icon: Icon(
                    Icons.settings_outlined,
                    color: palette.accent,
                  ),
                  tooltip: AppLocalizations.of(context).subSelectorTooltip,
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchController,
              style: TextStyle(color: palette.text, fontSize: 14),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _submitSearch(),
              decoration: InputDecoration(
                isDense: true,
                hintText: AppLocalizations.of(context).pcSubSearchHint,
                hintStyle: TextStyle(
                  color: palette.textSub.withValues(alpha: 0.6),
                  fontSize: 13,
                ),
                prefixIcon: AppIcon(
                  AppIcons.search01,
                  color: palette.accent,
                  size: AppIconSize.inline,
                ),
                suffixIcon: IconButton(
                  icon: Icon(
                    Icons.arrow_forward_rounded,
                    color: palette.accent,
                    size: 18,
                  ),
                  onPressed: _submitSearch,
                ),
                filled: true,
                fillColor: palette.layer,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 12),
            _buildLanguageTile(
              context: context,
              label: AppLocalizations.of(context).subSelectorOff,
              isSelected: controller.selectedTrack == null,
              onTap: () {
                controller.changeTrack(null);
                if (widget.playerProvider.state.showSubs) {
                  widget.playerProvider.toggleSubs();
                }
                Navigator.pop(context);
              },
              textStyle: textStyle,
            ),
            const Divider(height: 24, color: Colors.white24),
            if (controller.isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: AppLoading()),
              )
            else if (controller.availableTracks.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: Text(
                    AppLocalizations.of(context).subSelectorUnavailable,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: palette.textSub,
                    ),
                  ),
                ),
              )
            else
              Flexible(
                child: SingleChildScrollView(
                  child: Builder(
                    builder: (context) {
                      final tracks = controller.availableTracks;
                      final labels = SubtitleLabels.buildLabels(
                        tracks,
                        episodeNumber: widget.episodeNumber,
                      );
                      return Column(
                        children: List.generate(tracks.length, (i) {
                          final track = tracks[i];
                          final isSelected =
                              controller.selectedTrack?.url == track.url;
                          return _buildLanguageTile(
                            context: context,
                            label: labels[i],
                            isSelected: isSelected,
                            onTap: () async {
                              await controller.changeTrack(
                                track,
                                headers: widget.headers,
                              );
                              if (!mounted ||
                                  controller.selectedTrack != track ||
                                  controller.errorMessage != null)
                                return;
                              widget.playerProvider.toggleSubs(action: true);
                              Navigator.pop(this.context);
                            },
                            textStyle: textStyle,
                          );
                        }),
                      );
                    },
                  ),
                ),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _buildLanguageTile({
    required BuildContext context,
    required String label,
    String? subtitle,
    required bool isSelected,
    required VoidCallback onTap,
    TextStyle? textStyle,
  }) {
    final palette = context.appColors;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isSelected
            ? palette.accent.withValues(alpha: 0.15)
            : palette.layer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isSelected ? palette.accent : Colors.transparent,
          width: 1.5,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          title: Text(
            label,
            style: textStyle?.copyWith(
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          subtitle: subtitle != null
              ? Text(
                  subtitle,
                  style: TextStyle(color: palette.textSub, fontSize: 12),
                )
              : null,
          trailing: isSelected
              ? Icon(Icons.check_circle_rounded, color: palette.accent)
              : Icon(Icons.circle_outlined, color: palette.textSub),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          onTap: onTap,
        ),
      ),
    );
  }
}

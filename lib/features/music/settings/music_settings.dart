import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/audio/audio_text.dart';
import 'package:kumaanime/features/audio/spatial_settings.dart';
import 'package:kumaanime/features/music/player/music_art_design.dart';
import 'package:kumaanime/features/music/widgets/music_theme.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicAmbient.dart';
import 'package:kumaanime/ui/pages/music/trackWidgets.dart';
import 'package:kumaanime/ui/pages/settingPages/audio.dart'
    show openEqualizerPage;
import 'package:material_ui/material_ui.dart';

part 'appearance_preview.dart';
part 'settings_controls.dart';
part 'settings_layout.dart';

Future<void> openMusicSettings(BuildContext context, MusicController music) =>
    _openPage(context, music, null);

Future<void> _openPage(
  BuildContext context,
  MusicController music,
  _Category? category,
) async {
  final page = MusicTheme(
    music: music,
    child: _SettingsPage(music: music, category: category),
  );
  await Navigator.of(context).push<void>(
    AppAnimations.disabled(context)
        ? PageRouteBuilder<void>(
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (_, _, _) => page,
          )
        : MaterialPageRoute<void>(builder: (_) => page),
  );
}

class _SettingsPage extends StatefulWidget {
  const _SettingsPage({required this.music, required this.category});

  final MusicController music;
  final _Category? category;

  @override
  State<_SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<_SettingsPage> {
  String _query = '';
  final _preview = ValueNotifier<(_Setting, double)?>(null);
  MusicController get music => widget.music;
  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void dispose() {
    _preview.dispose();
    super.dispose();
  }

  void _search(String input) {
    final query = input.trim().toLowerCase();
    if (query == _query) return;
    setState(() => _query = query);
  }

  @override
  Widget build(BuildContext context) {
    final id = Localizations.localeOf(context).languageCode == 'id';
    final category = widget.category;
    final title =
        category?.title.text(id) ??
        (id ? 'Pengaturan musik' : 'Music settings');
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    final colors = context.appColors;
    final safeHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewPaddingOf(context).vertical -
        MediaQuery.viewInsetsOf(context).bottom;
    final titleHeight = MediaQuery.textScalerOf(context).scale(26);
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              child: CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  PinnedHeaderSliver(
                    child: ColoredBox(
                      color: colors.background,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Row(
                          children: [
                            AppIconButton(
                              icon: Icons.arrow_back_rounded,
                              backgroundColor: colors.layer,
                              tooltip: MaterialLocalizations.of(context)
                                  .backButtonTooltip,
                              onPressed: () => Navigator.of(context).maybePop(),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Semantics(
                                header: true,
                                child: Text(
                                  title,
                                  maxLines: safeHeight < 400 ? 1 : 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: colors.typography.title.copyWith(
                                    fontSize: 26,
                                    letterSpacing: -.65,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (category == _Category.appearance)
                    if (safeHeight >= 500 + titleHeight * 3)
                      PinnedHeaderSliver(
                        child: _AppearancePreview(
                          music: music,
                          preview: _preview,
                          id: id,
                        ),
                      )
                    else
                      SliverToBoxAdapter(
                        child: _AppearancePreview(
                          music: music,
                          preview: _preview,
                          id: id,
                        ),
                      ),
                  if (category == null)
                    SliverToBoxAdapter(
                      child: AppSearchField(
                        margin: const EdgeInsets.symmetric(
                          vertical: AppSpacing.sm,
                        ),
                        hint: id ? 'Cari pengaturan' : 'Search settings',
                        debounce: Duration.zero,
                        onChanged: _search,
                      ),
                    ),
                  if (category == null && _query.isEmpty)
                    _home(id)
                  else if (category == _Category.appearance ||
                      _query.isNotEmpty)
                    ListenableBuilder(
                      listenable: Listenable.merge([music, music.preferences]),
                      builder: (_, _) => _settings(id),
                    )
                  else
                    _settings(id),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.xxxl),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _equalizer() {
    final loc = AppLocalizations.of(context);
    return FluentNavTile(
      icon: AppIcons.slidersHorizontal,
      title: loc.audioFxEqualizer,
      description: '${loc.audioFxProfiles} · ${loc.audioFxPreamp}',
      onTap: () => openEqualizerPage(context, android: true),
    );
  }

  Widget _spatial(bool id) {
    final text = AudioText(id);
    return FluentNavTile(
      icon: AppIcons.headphones,
      title: text.spatial,
      description: text.spatialDetail,
      onTap: () => openAudioPage(context, const SpatialAudioPage()),
    );
  }

  Widget _home(bool id) {
    Widget link(_Category category) => FluentNavTile(
      icon: category.icon,
      title: category.title.text(id),
      description: category.summary.text(id),
      onTap: () {
        FocusScope.of(context).unfocus();
        _openPage(context, music, category);
      },
    );

    return SliverList.list(
      children: [
        FluentOverline(id ? 'Mendengarkan' : 'Listening'),
        FluentTileGroup(
          margin: EdgeInsets.zero,
          children: [link(_Category.playback), link(_Category.controls)],
        ),
        FluentOverline(id ? 'Personalisasi' : 'Personalization'),
        FluentTileGroup(
          margin: EdgeInsets.zero,
          children: [link(_Category.appearance)],
        ),
        FluentOverline(id ? 'Perangkat' : 'Device'),
        FluentTileGroup(
          margin: EdgeInsets.zero,
          children: [
            if (_android) _equalizer(),
            _spatial(id),
            link(_Category.data),
          ],
        ),
      ],
    );
  }

  Widget _settings(bool id) {
    bool available(_Setting setting) => switch (setting) {
      _Setting.fullBleed => music.playerStyle.supportsFullBleed,
      _Setting.artworkScale =>
        !music.playerStyle.supportsFullBleed || !music.preferences.fullBleed,
      _Setting.blur =>
        music.backgroundStyle == MusicBackgroundStyle.blur &&
            music.preferences.dynamicColors,
      _Setting.pauseOnDisconnect =>
        _android || (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS),
      _Setting.windDown ||
      _Setting.wifiSaver ||
      _Setting.meteredSaver => _android,
      _ => true,
    };

    final children = <Widget>[];
    final loc = AppLocalizations.of(context);
    for (final group in _Group.values) {
      if (widget.category != null && group.category != widget.category)
        continue;
      final all =
          _query.isEmpty ||
          group.title.matches(_query) ||
          group.category.title.matches(_query);
      final rows = <Widget>[
        if (group == _Group.playback && _android) ...[
          if (all || loc.musicNativeSources.toLowerCase().contains(_query))
            FluentTile(
              icon: AppIcons.audioWave01,
              title: loc.musicAudioLibrary,
              description: loc.musicNativeSources,
            ),
          if (all || loc.audioFxEqualizer.toLowerCase().contains(_query))
            _equalizer(),
        ],
        if (group == _Group.playback &&
            (all || loc.musicAudioSources.toLowerCase().contains(_query)))
          FluentTile(
            icon: AppIcons.headphones,
            title: 'YouTube Music',
            description: loc.musicAudioSources,
          ),
        if (group == _Group.playback &&
            (all ||
                ('Spatial Audio', 'Audio Spasial').matches(_query) ||
                AudioText(id).spatialDetail.toLowerCase().contains(_query)))
          _spatial(id),
        for (final setting in group.settings)
          if (available(setting) && (all || setting.matches(_query)))
            _SettingControl(
              key: ValueKey(setting),
              preview: widget.category == _Category.appearance
                  ? _preview
                  : null,
              setting: setting,
              music: music,
              id: id,
            ),
      ];
      if (rows.isEmpty) continue;
      final heading = group.title.text(id);
      children.add(
        FluentOverline(
          _query.isEmpty
              ? heading
              : '${group.category.title.text(id)} · $heading',
        ),
      );
      children.add(
        FluentTileGroup(
          key: ValueKey(group),
          margin: EdgeInsets.zero,
          dividerIndent: AppSpacing.lg,
          children: rows,
        ),
      );
    }
    if (children.isEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Semantics(
            liveRegion: true,
            child: Text(
              id ? 'Tidak ada pengaturan yang cocok.' : 'No matching settings.',
              style: context.appColors.typography.bodySub,
            ),
          ),
        ),
      );
    }
    return SliverList.list(children: children);
  }
}

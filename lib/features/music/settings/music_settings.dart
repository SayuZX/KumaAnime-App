import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/music/audio/android_music_audio.dart';
import 'package:kumaanime/features/music/controllers/music_preferences.dart';
import 'package:kumaanime/features/music/player/music_art_design.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicAmbient.dart';
import 'package:kumaanime/ui/pages/music/trackWidgets.dart';
import 'package:kumaanime/features/music/widgets/music_theme.dart';
import 'package:material_ui/material_ui.dart';

part 'appearance_preview.dart';
part 'settings_layout.dart';
part 'settings_controls.dart';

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
  bool get _playbackVisible =>
      widget.category == _Category.playback || _query.isNotEmpty;
  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _audius => _android && music.current?.isAudius == true;
  bool _showSpeed = false;
  (Object?, bool, bool, bool)? _session;
  Future<bool>? _equalizer;

  @override
  void initState() {
    super.initState();
    if (widget.category == null || widget.category == _Category.playback) {
      music.addListener(_playbackChanged);
      _updateCapabilities();
    }
  }

  @override
  void dispose() {
    music.removeListener(_playbackChanged);
    _preview.dispose();
    super.dispose();
  }

  // Audio effects depend on an active Android audio session, not just a device.
  bool _updateCapabilities() {
    final speed = music.current != null && music.speeds.length > 1;
    final session = _playbackVisible && music.current?.isAudius == true
        ? (music.current, music.loading, music.playing, music.continuousQueue)
        : null;
    if (session == _session && speed == _showSpeed) return false;
    if (session != _session) {
      _session = session;
      _equalizer = session == null || !_android
          ? null
          : AndroidMusicAudio.hasEqualizer();
    }
    _showSpeed = speed;
    return true;
  }

  void _playbackChanged() {
    if (_playbackVisible && _updateCapabilities()) setState(() {});
  }

  void _search(String input) {
    final query = input.trim().toLowerCase();
    if (query == _query) return;
    setState(() {
      _query = query;
      _updateCapabilities();
    });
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
                  else
                    FutureBuilder<bool>(
                      future: _equalizer,
                      builder: (context, snapshot) {
                        Widget settings() => _settings(
                          id,
                          snapshot.connectionState == ConnectionState.done &&
                              snapshot.data == true,
                        );
                        if (category != _Category.appearance &&
                            _query.isEmpty) {
                          return settings();
                        }
                        return ListenableBuilder(
                          listenable: Listenable.merge([
                            music,
                            music.preferences,
                          ]),
                          builder: (_, _) => settings(),
                        );
                      },
                    ),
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
          children: [link(_Category.data)],
        ),
      ],
    );
  }

  Widget _settings(bool id, bool hasEqualizer) {
    bool available(_Setting setting) => switch (setting) {
      _Setting.fullBleed => music.playerStyle.supportsFullBleed,
      _Setting.artworkScale =>
        !music.playerStyle.supportsFullBleed || !music.preferences.fullBleed,
      _Setting.blur =>
        music.backgroundStyle == MusicBackgroundStyle.blur &&
            music.preferences.dynamicColors,
      _Setting.resumeOnFocus => music.current?.isAudius == true,
      _Setting.normalize ||
      _Setting.skipSilence ||
      _Setting.pauseOnDisconnect => _audius,
      _Setting.crossfade ||
      _Setting.preloadNext => _audius && music.continuousQueue,
      _Setting.equalizer => _audius && hasEqualizer,
      _Setting.speed => _showSpeed,
      _Setting.wifiSaver || _Setting.meteredSaver => _android,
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
        if (group == _Group.audio &&
            _android &&
            (all ||
                loc.musicBackgroundAudio.toLowerCase().contains(_query) ||
                loc.musicBackgroundAudioHint.toLowerCase().contains(_query)))
          ListenableBuilder(
            listenable: music.preferences,
            builder: (_, _) => FluentSwitchTile(
              title: loc.musicBackgroundAudio,
              description: loc.musicBackgroundAudioHint,
              value: music.preferences.backgroundAudio,
              onChanged: (value) => music.preferences.backgroundAudio = value,
            ),
          ),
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

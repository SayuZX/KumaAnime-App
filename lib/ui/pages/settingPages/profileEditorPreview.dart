import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/cosmetics.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
import 'package:kumaanime/features/nchat/profile/decoration_flags.dart';
import 'package:kumaanime/features/profile_customization/models/preview_motion.dart';
import 'package:kumaanime/features/profile_customization/widgets/decoration_preview.dart';
import 'package:kumaanime/features/profile_customization/widgets/preview_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class ProfileEditorPreview extends StatefulWidget {
  const ProfileEditorPreview({
    super.key,
    required this.original,
    required this.profile,
    required this.selection,
  });

  final UserProfile original, profile;
  final String Function(DecorationSlot) selection;

  @override
  State<ProfileEditorPreview> createState() => _ProfileEditorPreviewState();
}

class _ProfileEditorPreviewState extends State<ProfileEditorPreview> {
  final _controller = DecorationController.instance;
  final _scroll = ScrollController();
  late final _changes = Listenable.merge([
    _controller,
    ProfileDecorationFlags.effects,
    ProfileDecorationFlags.avatar,
  ]);
  bool _before = false;
  bool? _dark;
  int _replay = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _play({bool? before, bool? dark}) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _before = before ?? _before;
      _dark = dark ?? _dark;
      _replay++;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _changes,
    builder: (context, _) {
      final profile = _before ? widget.original : widget.profile;
      final selection = _before ? _controller.selected : widget.selection;
      final dark = _dark ?? context.appColors.isDark;
      final canReplay = canReplayPreview(context, profile.profileEffect, selection);
      final effect = selection(DecorationSlot.effect);
      return PreviewPalette(
        dark: dark,
        child: Scaffold(
          body: Column(
            children: [
              Expanded(
                child: CustomScrollView(
                  controller: _scroll,
                  slivers: [
                    NovaCollapsibleAppBar(title: AppLocalizations.of(context).epPreview),
                    SliverToBoxAdapter(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: NovaProfileMetrics.contentWidth),
                          child: DraftEffectViewport(
                            effectId: effect,
                            settings: profile.profileEffect,
                            replay: _replay,
                            complete: effect.startsWith('effect_'),
                            child: DraftProfileHeader(
                              profile: profile,
                              selection: selection,
                              replay: _replay,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: PreviewControls(
                  before: _before,
                  onCompare: (value) => _play(before: value),
                  dark: dark,
                  onBrightness: () => _play(dark: !dark),
                  onReplay: canReplay ? _play : null,
                  fullscreen: true,
                  onFullscreen: () => Navigator.pop(context),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

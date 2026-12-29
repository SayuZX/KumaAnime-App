import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

/// A local override: the application's theme and other routes never change.
class MusicTheme extends StatefulWidget {
  const MusicTheme({
    super.key,
    required this.music,
    required this.child,
    this.amoled = false,
  });

  final MusicController music;
  final Widget child;
  final bool amoled;

  @override
  State<MusicTheme> createState() => _MusicThemeState();
}

class _MusicThemeState extends State<MusicTheme> {
  ThemeData? _override;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _override = null;
  }

  @override
  void didUpdateWidget(MusicTheme oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.amoled != oldWidget.amoled) _override = null;
  }

  @override
  Widget build(BuildContext context) {
    final nova = Theme.of(context);
    return ListenableBuilder(
      listenable: widget.music.preferences,
      child: widget.child,
      builder: (context, child) {
        final sync = widget.music.preferences.syncTheme && !widget.amoled;
        final data = sync
            ? nova
            : (_override ??= AppTheme.build(
                widget.amoled ? AppColors.amoled : AppColors.dark,
                fontFamily: nova.textTheme.bodyLarge?.fontFamily,
              ));
        return Theme(data: data, child: child!);
      },
    );
  }
}

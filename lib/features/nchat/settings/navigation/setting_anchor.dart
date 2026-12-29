import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

class SettingsTarget extends InheritedWidget {
  const SettingsTarget({super.key, required this.id, required super.child});
  final String id;
  @override
  bool updateShouldNotify(SettingsTarget oldWidget) => oldWidget.id != id;
}

/// Anchors can also mount after a page's asynchronous load has finished.
class SettingsAnchor extends StatefulWidget {
  const SettingsAnchor({super.key, required this.id, required this.child});
  final String id;
  final Widget child;
  @override
  State<SettingsAnchor> createState() => _SettingsAnchorState();
}

class _SettingsAnchorState extends State<SettingsAnchor> {
  String? _shown;
  bool _lit = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final target = context
        .dependOnInheritedWidgetOfExactType<SettingsTarget>()
        ?.id;
    if (target != widget.id || _shown == target) return;
    _shown = target;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final duration = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : NChatTokens.normal;
      await Scrollable.ensureVisible(
        context,
        alignment: .3,
        duration: duration,
        curve: AppAnimations.curve,
      );
      if (!mounted) return;
      setState(() => _lit = true);
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      if (mounted) setState(() => _lit = false);
    });
  }

  @override
  Widget build(BuildContext context) => _shown == null
      ? widget.child
      : AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : NChatTokens.fast,
          foregroundDecoration: BoxDecoration(
            border: Border.all(
              color: context.appColors.accent.withValues(alpha: _lit ? 1 : 0),
            ),
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: widget.child,
        );
}

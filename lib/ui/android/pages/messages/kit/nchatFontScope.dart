import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/messages/nchatPrefsService.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';

class NChatFontScope extends StatelessWidget {
  const NChatFontScope({super.key, required this.child});

  final Widget child;

  static void watchDisplay(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<_ChatDisplay>();
  }

  static String get fontFamily {
    final configured = currentUserSettings?.fontFamily?.trim();
    return configured == null || configured.isEmpty ? 'NotoSans' : configured;
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    return ListenableBuilder(
      listenable: NChatPrefsService.instance,
      child: NChatPerformanceActivity(
        child: Theme(
          data: base.copyWith(
            textTheme: base.textTheme.apply(fontFamily: fontFamily),
            primaryTextTheme: base.primaryTextTheme.apply(fontFamily: fontFamily),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(fontFamily: fontFamily),
            child: child,
          ),
        ),
      ),
      builder: (context, content) {
        final prefs = NChatPrefsService.instance.prefs;
        final media = MediaQuery.of(context);
        return _ChatDisplay(
          prefs: prefs,
          child: MediaQuery(
            data: prefs.reduceChatMotion
                ? media.copyWith(disableAnimations: true)
                : media,
            child: content!,
          ),
        );
      },
    );
  }
}

class _ChatDisplay extends InheritedWidget {
  const _ChatDisplay({required this.prefs, required super.child});
  final NChatDisplayPrefs prefs;

  @override
  bool updateShouldNotify(_ChatDisplay oldWidget) => oldWidget.prefs != prefs;
}

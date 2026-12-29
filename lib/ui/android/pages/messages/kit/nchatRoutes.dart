import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatFontScope.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

class NChatRoutes {
  static Future<T?> push<T>(
    BuildContext context,
    Widget page, {
    bool fullscreenDialog = false,
  }) {
    return Navigator.of(context)
        .push<T>(_route<T>(context, page, fullscreenDialog));
  }

  static Future<T?> replace<T>(BuildContext context, Widget page) {
    return Navigator.of(context)
        .pushReplacement<T, void>(_route<T>(context, page, false));
  }

  static PageRoute<T> _route<T>(
    BuildContext context,
    Widget page,
    bool fullscreenDialog,
  ) {
    final scoped = NChatFontScope(child: page);
    if (NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      return _InstantChatRoute<T>(
        fullscreenDialog: fullscreenDialog,
        builder: (_) => scoped,
      );
    }
    return MaterialPageRoute<T>(
      fullscreenDialog: fullscreenDialog,
      builder: (_) => scoped,
    );
  }
}

// Keep the platform's interactive back gesture even with motion disabled.
class _InstantChatRoute<T> extends MaterialPageRoute<T> {
  _InstantChatRoute({required super.builder, required super.fullscreenDialog});

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;
}

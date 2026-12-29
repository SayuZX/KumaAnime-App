import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/core/ui/ui.dart';

class NetworkCheck {
  static Future<bool> isOnline() async {
    try {
      final result = await InternetAddress.lookup('google.com');
      return result.isNotEmpty && result[0].rawAddress.isNotEmpty;
    } on SocketException catch (_) {
      return false;
    }
  }
}

class KumaOfflineState extends StatefulWidget {
  final Future<void> Function() onRetry;
  final Widget? skeleton;
  final Duration skeletonHold;
  final bool compact;
  final bool scrollable;
  final bool isOffline;

  const KumaOfflineState({
    super.key,
    required this.onRetry,
    this.skeleton,
    this.skeletonHold = const Duration(milliseconds: 700),
    this.compact = false,
    this.scrollable = false,
    this.isOffline = true,
  });

  @override
  State<KumaOfflineState> createState() => _KumaOfflineStateState();
}

class _KumaOfflineStateState extends State<KumaOfflineState> {
  bool _holding = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.skeleton != null && !AppAnimations.reduce) {
      _timer = Timer(widget.skeletonHold, () {
        if (mounted) setState(() => _holding = false);
      });
    } else {
      _holding = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_holding && widget.skeleton != null) return widget.skeleton!;
    return AndroidStateView(
      kind:
          widget.isOffline ? AndroidStateKind.offline : AndroidStateKind.error,
      onAction: widget.onRetry,
      scrollable: widget.scrollable,
      compact: widget.compact,
    );
  }
}

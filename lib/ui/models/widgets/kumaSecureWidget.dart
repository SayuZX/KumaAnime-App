import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/security/securityInit.dart';

class KumaSecureWidget extends StatelessWidget {
  final Widget child;

  const KumaSecureWidget({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (kDebugMode || !Platform.isAndroid) return child;

    return ValueListenableBuilder<bool>(
      valueListenable: SecurityInit.verified,
      builder: (context, verified, _) {
        if (!verified) {
          return Material(
            color: Colors.black,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.shield, size: 64, color: Colors.redAccent),
                    const SizedBox(height: 16),
                    const Text(
                      'Security check failed.\nReinstall from official source.',
                      style: TextStyle(color: Colors.white, fontSize: 16),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    OutlinedButton(
                      onPressed: () => exit(0),
                      child: const Text('Exit'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return child;
      },
    );
  }
}

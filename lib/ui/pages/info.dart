import 'dart:io';

import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';
import 'package:kumaanime/ui/pages/info/infoDesktop.dart';
import 'package:kumaanime/ui/pages/info/infoMobile.dart';
import 'package:kumaanime/ui/android/pages/info/androidInfoPage.dart';
import 'package:material_ui/material_ui.dart';

import 'package:provider/provider.dart';

class Info extends StatelessWidget {
  final int id;
  final int? episode;
  final WatchHistoryEntry? history;
  const Info({super.key, required this.id, this.episode, this.history});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (context) => InfoProvider(id)..init(history: history),
      builder: (context, child) {
        if (Platform.isAndroid) return AndroidInfoPage(targetEpisode: episode);
        if (Platform.isWindows || Platform.isLinux) return const InfoDesktop();
        return const InfoMobile();
      },
    );
  }
}

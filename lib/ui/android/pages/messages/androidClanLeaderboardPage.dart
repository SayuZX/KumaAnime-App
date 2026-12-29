import 'package:kumaanime/features/nchat/leaderboard/leaderboard.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';

class AndroidClanLeaderboardPage extends StatelessWidget {
  const AndroidClanLeaderboardPage({super.key, this.seasonal = false});
  final bool seasonal;

  static Future<void> open(BuildContext context, {bool seasonal = false}) =>
      NChatRoutes.push(context, AndroidClanLeaderboardPage(seasonal: seasonal));

  @override
  Widget build(BuildContext context) =>
      NovaLeaderboard(clans: true, seasonal: seasonal);
}

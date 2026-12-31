import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/account/androidFriendsPage.dart';
import 'package:kumaanime/ui/android/pages/account/friendActions.dart';

void main() {
  Future<void> mount(
    WidgetTester tester,
    Widget child,
    Size size,
    double scale,
  ) async {
    final colors = appTheme = size.width > size.height
        ? AppColors.light
        : AppColors.dark;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(colors),
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, body) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.linear(scale),
          ),
          child: body!,
        ),
        home: child,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'signed-out request links never display a previous account’s friends',
    (tester) async {
      await mount(
        tester,
        const AndroidFriendsPage(showRequests: true),
        const Size(375, 812),
        1.8,
      );
      expect(find.text('Sign in to find and add friends.'), findsOneWidget);
      expect(find.byType(FriendRow), findsNothing);
      expect(find.byType(AppSearchField), findsNothing);
    },
  );

  testWidgets(
    'profile actions follow pending, accepted, and blocked states without resending',
    (tester) async {
      final status = ValueNotifier<String?>('outgoing');
      addTearDown(status.dispose);
      final actions = <FriendAction>[];
      await mount(
        tester,
        Scaffold(
          body: ValueListenableBuilder<String?>(
            valueListenable: status,
            builder: (context, value, _) => ProfileFriendButton(
              status: value,
              busy: false,
              onAction: actions.add,
              retry: () => status.value = 'incoming',
            ),
          ),
        ),
        const Size(340, 640),
        1.8,
      );
      await tester.tap(find.text('Cancel request'));
      status.value = 'error';
      await tester.pump();
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.tap(find.text('Accept'));
      status.value = 'accepted';
      await tester.pump();
      await tester.tap(find.text('Remove'));
      status.value = 'blocked';
      await tester.pump();
      await tester.tap(find.text('Unblock'));
      expect(actions, [
        FriendAction.cancel,
        FriendAction.accept,
        FriendAction.remove,
        FriendAction.unblock,
      ]);
    },
  );
  for (final (size, scale) in [
    (const Size(375, 812), 1.8),
    (const Size(812, 375), 1.0),
  ]) {
    testWidgets(
      'requests keep separate, reachable accept and decline actions at $size',
      (tester) async {
        const peer = 'user-123';
        await mount(
          tester,
          Scaffold(
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FriendRow(
                  key: const ValueKey(peer),
                  entry: const FriendEntry(
                    uid: peer,
                    nickname: 'A long friend display name',
                    username: 'a_long_friend_handle',
                    status: 'incoming',
                  ),
                  owner: 'viewer',
                  discovery: null,
                  onPreview: null,
                  onHidden: () {},
                ),
              ),
            ),
          ),
          size,
          scale,
        );
        final accept = find.byTooltip('Accept');
        final decline = find.byTooltip('Decline');
        expect(accept.hitTestable(), findsOneWidget);
        expect(decline.hitTestable(), findsOneWidget);
        expect(
          tester.getRect(accept).overlaps(tester.getRect(decline)),
          isFalse,
        );
        final plate = tester.getRect(find.byType(NovaNameplate));
        expect(plate.overlaps(tester.getRect(find.byType(FluentAvatar))), isFalse);
        expect(plate.overlaps(tester.getRect(decline)), isFalse);
        expect(plate.overlaps(tester.getRect(accept)), isFalse);
        expect(
          tester.widget<NovaNameplate>(find.byType(NovaNameplate)).animate,
          isFalse,
        );
        await tester.tap(find.byTooltip('Show more'));
        await tester.pumpAndSettle();
        expect(find.text('Mutual friends'), findsOneWidget);
        expect(find.text('Block'), findsOneWidget);
        expect(find.text('Remove'), findsNothing);
      },
    );
  }
}

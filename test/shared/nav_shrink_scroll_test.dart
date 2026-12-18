/// b128 scroll-shrink nav (user 2026-12-05: "scroll down karte
/// navigation chota, upar pe AniBee ka tarha banado"): the bottom pill
/// shrinks the moment the user scrolls down a tab page, expands the moment
/// they scroll up or return to the top, and stays tappable in both states.
///
/// Rendered through the real shell (mobile branch), not the bare nav widget:
/// the scroll listener lives in [AppScaffold], so this is where the shrink
/// has to be proven. Fuse defaults apply: the ADAPTIVE nav-bar style (the
/// shrink morph composes with Nuvio's label collapse there), the Settings
/// gear opt-in OFF, no hidden tabs, Zenith geometry (19 pt gutters,
/// 21 pt bottom gap) and the fifth tab labelled Stremio.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:reicons/reicons.dart';
import 'package:raja/core/providers/device_info_provider.dart';
import 'package:raja/features/settings/presentation/general_settings_provider.dart';
import 'package:raja/l10n/generated/app_localizations.dart';
import 'package:raja/shared/widgets/app_scaffold.dart';
import 'package:raja/shared/widgets/custom_bottom_nav.dart';

void main() {
  /// A phone page that scrolls both ways: a horizontal row on top, then
  /// forty tall rows below it.
  Widget page() => ListView(
    key: const Key('nav-shrink-vertical'),
    children: [
      SizedBox(
        height: 120,
        child: ListView(
          key: const Key('nav-shrink-horizontal'),
          scrollDirection: Axis.horizontal,
          children: [
            for (var i = 0; i < 20; i++)
              SizedBox(width: 120, child: Center(child: Text('Card $i'))),
          ],
        ),
      ),
      for (var i = 0; i < 40; i++)
        SizedBox(height: 100, child: Center(child: Text('Item $i'))),
    ],
  );

  Future<GoRouter> pumpShell(WidgetTester tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) =>
              AppScaffold(navigationShell: shell),
          branches: [
            for (final path in const [
              '/home',
              '/search',
              '/extensions',
              '/library',
              '/browse',
              '/settings',
            ])
              StatefulShellBranch(
                routes: [
                  GoRoute(path: path, builder: (_, _) => page()),
                ],
              ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceProfileProvider.overrideWithValue(
            const AsyncValue.data(
              DeviceProfile(isTv: false, isTablet: false),
            ),
          ),
          generalSettingsProvider.overrideWithValue(const GeneralSettings()),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  Finder verticalList() => find.byKey(const Key('nav-shrink-vertical'));
  Finder horizontalList() => find.byKey(const Key('nav-shrink-horizontal'));

  /// The package pill's own Positioned (the rim's has a fixed height, the
  /// shell's content fill has a top).
  List<Positioned> pillPositioned(WidgetTester tester) => tester
      .widgetList<Positioned>(find.byType(Positioned))
      .where(
        (p) =>
            p.height == null && p.top == null && p.left != null && p.right != null,
      )
      .toList();

  testWidgets('scrolling down shrinks the pill at once', (tester) async {
    await pumpShell(tester);
    expect(find.text('Home'), findsOneWidget);

    await tester.drag(verticalList(), const Offset(0, -400));
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsNothing);
    expect(find.text('Search'), findsNothing);
    expect(find.text('Plugins'), findsNothing);
    expect(find.text('Library'), findsNothing);
    expect(find.text('Stremio'), findsNothing);
    // Icons only, still there.
    expect(find.byIcon(ReiconFilledIcons.home), findsOneWidget);
    expect(find.byIcon(ReiconFilledIcons.library), findsOneWidget);
    // And the shrunk pill still sits at the 21 pt gap, centered.
    final positioned = pillPositioned(tester);
    expect(positioned, hasLength(1));
    expect(positioned.single.left, CustomBottomNavBar.shrunkInsets);
    expect(positioned.single.right, CustomBottomNavBar.shrunkInsets);
    expect(positioned.single.bottom, CustomBottomNavBar.targetBottomGap);
  });

  testWidgets('scrolling up expands it again', (tester) async {
    await pumpShell(tester);
    await tester.drag(verticalList(), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsNothing);

    await tester.drag(verticalList(), const Offset(0, 400));
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
  });

  testWidgets('scrolling back to the top expands it', (tester) async {
    await pumpShell(tester);
    await tester.drag(verticalList(), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsNothing);

    await tester.fling(verticalList(), const Offset(0, 2000), 4000);
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('a horizontal row does not shrink it', (tester) async {
    await pumpShell(tester);
    await tester.drag(horizontalList(), const Offset(-300, 0));
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('tabs tap while shrunk, and the new tab re-expands', (
    tester,
  ) async {
    final router = await pumpShell(tester);
    await tester.drag(verticalList(), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsNothing);

    await tester.tap(find.byIcon(ReiconFilledIcons.library));
    await tester.pumpAndSettle();

    expect(router.state.matchedLocation, '/library');
    expect(find.text('Home'), findsOneWidget);
    // Re-expanded, not just labels back in the tree: the pill is back
    // at the expanded gutters and gap.
    final positioned = pillPositioned(tester);
    expect(positioned, hasLength(1));
    expect(positioned.single.left, CustomBottomNavBar.expandedInsets);
    expect(positioned.single.right, CustomBottomNavBar.expandedInsets);
    expect(positioned.single.bottom, CustomBottomNavBar.targetBottomGap);
  });

  // b131: the pill parks below the screen on Settings, and scrolling
  // Settings itself must not shrink it back into view — the shrink
  // never fires on the Settings branch and the park padding accounts
  // for the current morph state.
  testWidgets('scrolling Settings does not unpark the pill', (tester) async {
    final router = await pumpShell(tester);
    // Shrink first, so the park has to swallow a shrunk pill too.
    await tester.drag(verticalList(), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsNothing);

    router.go('/settings');
    await tester.pumpAndSettle();
    var positioned = pillPositioned(tester);
    expect(positioned, hasLength(1));
    // Parked: the pill's top edge (bottom + expanded height) is at
    // or below the screen bottom.
    expect(
      positioned.single.bottom! + CustomBottomNavBar.expandedPillHeight,
      lessThanOrEqualTo(0),
    );

    // Scroll Settings down: no shrink, no peek at the bottom edge.
    await tester.drag(verticalList(), const Offset(0, -400));
    await tester.pumpAndSettle();
    positioned = pillPositioned(tester);
    expect(positioned, hasLength(1));
    expect(
      positioned.single.bottom! + CustomBottomNavBar.expandedPillHeight,
      lessThanOrEqualTo(0),
    );

    // Back on a tab the pill returns expanded, at the 21 pt gap.
    router.go('/home');
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    positioned = pillPositioned(tester);
    expect(positioned, hasLength(1));
    expect(positioned.single.left, CustomBottomNavBar.expandedInsets);
    expect(positioned.single.bottom, CustomBottomNavBar.targetBottomGap);
  });
}

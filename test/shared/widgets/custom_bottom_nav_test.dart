import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_bottom_nav/liquid_glass_bottom_nav.dart';
import 'package:reicons/reicons.dart';
import 'package:raja/core/theme/theme_variant.dart';
import 'package:raja/l10n/generated/app_localizations.dart';
import 'package:raja/shared/widgets/custom_bottom_nav.dart';

/// The v20 bar: the `liquid_glass_bottom_nav` package's floating glass pill
/// with four Reicon icons — Filled, except Search which is Outline
/// (M M, 2026-11-14) — and the Stremio brand mark on the fifth tab
/// (user 2026-11-26). The package renders its glass only
/// on Impeller; in the test environment the renderer falls back, but the
/// tabs, labels, selection colour and tap routing are all plain widgets and
/// are what this tests.
void main() {
  Future<void> pump(
    WidgetTester tester,
    Brightness brightness, {
    int currentIndex = 0,
    void Function(int)? onTap,
    double labelFraction = 1.0,
    bool glowEnabled = true,
    bool glassEnabled = true,
    bool compactSize = false,
    bool shrunk = false,
    double? insets,
    double? pillHeight,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Stack(
          children: [
            const SizedBox.expand(),
            CustomBottomNavBar(
              currentIndex: currentIndex,
              onTap: onTap ?? (_) {},
              labelFraction: labelFraction,
              glowEnabled: glowEnabled,
              glassEnabled: glassEnabled,
              compactSize: compactSize,
              shrunk: shrunk,
              insets: insets ?? CustomBottomNavBar.expandedInsets,
              pillHeight: pillHeight ?? CustomBottomNavBar.expandedPillHeight,
            ),
          ],
        ),
      ),
    ),
  );

  testWidgets('shows all five tabs with their labels', (tester) async {
    await pump(tester, Brightness.dark);
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Plugins'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Stremio'), findsOneWidget);
  });

  testWidgets('shows the four Reicon icons and the Stremio mark', (
    tester,
  ) async {
    await pump(tester, Brightness.dark);
    await tester.pumpAndSettle();
    expect(find.byIcon(ReiconFilledIcons.home), findsOneWidget);
    // Search is Outline, not Filled (M M, 2026-11-14); the other two
    // stay Filled. The Stremio tab wears the brand mark, not a Reicon.
    expect(find.byIcon(ReiconIcons.search), findsOneWidget);
    expect(find.byIcon(ReiconFilledIcons.puzzle), findsOneWidget);
    expect(find.byIcon(ReiconFilledIcons.library), findsOneWidget);
    expect(find.byKey(const ValueKey('stremio-nav-icon')), findsOneWidget);
  });

  testWidgets('tapping a tab reports its index', (tester) async {
    var tapped = -1;
    await pump(tester, Brightness.dark, onTap: (i) => tapped = i);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(tapped, 3);
  });

  testWidgets('the selected tab wears the theme accent on its dark bubble', (
    tester,
  ) async {
    await pump(tester, Brightness.dark, currentIndex: 2);
    await tester.pumpAndSettle();
    // Build 110 (user 2026-11-21 01:44): nav-follows-accent is back —
    // the selected tab takes colorScheme.primary (the user's accent)
    // on the package's dark bubble; build 109's white is gone.
    final accent = Theme.of(tester.element(find.byType(CustomBottomNavBar)))
        .colorScheme
        .primary;
    expect(
      tester.widget<Icon>(find.byIcon(ReiconFilledIcons.puzzle)).color,
      accent,
    );
    // ... and an unselected tab does not wear it.
    expect(
      tester.widget<Icon>(find.byIcon(ReiconFilledIcons.home)).color,
      isNot(accent),
    );
  });

  testWidgets('the legacy fallback renders the same tabs', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Stack(
            children: [
              const SizedBox.expand(),
              CustomBottomNavBar(
                currentIndex: 0,
                onTap: (_) {},
                impellerSupported: false,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Plugins'), findsOneWidget);
    expect(find.byKey(const ValueKey('stremio-nav-icon')), findsOneWidget);
  });

  // v20+21: the pill must sit at the bottom edge on iOS. The package
  // positions its root Positioned at
  // MediaQuery.padding.bottom + insets, so with the shell's MediaQuery
  // override the pill's bottom must equal targetBottomGap even when the
  // real safe-area padding is 34 (iPhone home indicator).
  testWidgets('pill lands at the bottom edge on an iPhone-like safe area', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            padding: EdgeInsets.only(bottom: 34),
          ),
          child: Scaffold(
            body: Stack(
              children: [
                const SizedBox.expand(),
                Builder(
                  builder: (context) {
                    final mq = MediaQuery.of(context);
                    return MediaQuery(
                      data: mq.copyWith(
                        padding: mq.padding.copyWith(
                          bottom: CustomBottomNavBar.navPaddingBottom(context),
                        ),
                      ),
                      child: CustomBottomNavBar(currentIndex: 0, onTap: (_) {}),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The package's root Positioned: left/right are the side margins
    // (insets = 19, Zenith-style) and bottom is the pill's gap from the
    // screen edge. The neutral rim is a second Positioned with the same
    // margins but a fixed height, so it is filtered out here.
    final positioned = tester
        .widgetList<Positioned>(find.byType(Positioned))
        .where((p) => p.left == 19.0 && p.right == 19.0 && p.height == null)
        .toList();
    expect(positioned, hasLength(1));
    expect(positioned.single.bottom, CustomBottomNavBar.targetBottomGap);
  });

  testWidgets('navPaddingBottom sets the pill to the target gap', (
    tester,
  ) async {
    double? seen34;
    double? seen0;
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            MediaQuery(
              data: const MediaQueryData(padding: EdgeInsets.only(bottom: 34)),
              child: Builder(
                builder: (context) {
                  seen34 = CustomBottomNavBar.navPaddingBottom(context);
                  return const SizedBox.shrink();
                },
              ),
            ),
            MediaQuery(
              data: const MediaQueryData(padding: EdgeInsets.zero),
              child: Builder(
                builder: (context) {
                  seen0 = CustomBottomNavBar.navPaddingBottom(context);
                  return const SizedBox.shrink();
                },
              ),
            ),
          ],
        ),
      ),
    );
    // Build 109: the padding is exactly gap − insets (2 since the
    // Zenith-style bar, when gap went 20 → 21 and insets 16 → 19) — it
    // lowers the pill on iOS (real 34) and raises it on Android (real
    // 0), so the pill lands 21 pt up on both.
    expect(seen34, 2.0);
    expect(seen0, 2.0);
  });

  test('content clearance covers the pill top plus buffer', () {
    expect(CustomBottomNavBar.targetBottomGap, 21.0);
    // 21 (gap) + 63 (pill) + 12 (buffer).
    expect(CustomBottomNavBar.contentClearance, 96.0);
  });

  testWidgets('the pill is 63 pt tall', (tester) async {
    await pump(tester, Brightness.dark);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(LiquidGlassNavBar)).height, 63.0);
  });

  // Nuvio ADAPTIVE/COMPACT: at labelFraction 0 the labels are gone
  // (Opacity 0, zero height — still in the tree, so the icons stay put)
  // and the pill narrows by Nuvio's 30 pt (19 → 49 gutters) AND shortens
  // by its label stack (63 → 47 — Nuvio 65 → 48, same mechanism, Fuse's
  // label gap is 2 pt where Nuvio's is 3).
  testWidgets('collapsed labels hide and the pill narrows', (tester) async {
    await pump(tester, Brightness.dark, labelFraction: 0.0);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(LiquidGlassNavBar)).height, 47.0);
    final opacities = tester.widgetList<Opacity>(find.byType(Opacity));
    expect(opacities, hasLength(5));
    expect(opacities.map((o) => o.opacity), everyElement(0.0));
    final positioned = tester
        .widgetList<Positioned>(find.byType(Positioned))
        .where((p) => p.left == 49.0 && p.right == 49.0 && p.height == null)
        .toList();
    expect(positioned, hasLength(1));
    expect(positioned.single.bottom, CustomBottomNavBar.targetBottomGap);
  });

  // Nuvio COMPACT (compactSize): 24 pt icons (vs 28) and a pill 8
  // shorter at every fraction — 55 expanded, 39 collapsed (Nuvio
  // 56 / 40). The shell pins COMPACT at labelFraction 0, so the
  // on-screen compact pill is 39.
  testWidgets('compact style uses Nuvio compact sizing', (tester) async {
    await pump(
      tester,
      Brightness.dark,
      labelFraction: 1.0,
      compactSize: true,
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(LiquidGlassNavBar)).height, 55.0);
    await pump(
      tester,
      Brightness.dark,
      labelFraction: 0.0,
      compactSize: true,
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(LiquidGlassNavBar)).height, 39.0);
    expect(
      tester.widget<Icon>(find.byIcon(ReiconFilledIcons.home)).size,
      24.0,
    );
  });

  testWidgets('expanded labels are fully shown', (tester) async {
    await pump(tester, Brightness.dark, labelFraction: 1.0);
    await tester.pumpAndSettle();
    final opacities = tester.widgetList<Opacity>(find.byType(Opacity));
    expect(opacities, hasLength(5));
    expect(opacities.map((o) => o.opacity), everyElement(1.0));
  });

  // Nuvio's nav-bar glow: the resting selection bubble wears a soft
  // accent halo; switching the glow off leaves the plain tinted bubble.
  // The bubble is the only AnimatedContainer in the resting Impeller
  // bar, so it is found by its 14% accent fill.
  testWidgets('the selection bubble glows by default', (tester) async {
    await pump(tester, Brightness.dark);
    await tester.pumpAndSettle();
    final accent = Theme.of(
      tester.element(find.byType(CustomBottomNavBar)),
    ).colorScheme.primary;
    final bubbles = tester
        .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
        .where((w) {
          final d = w.decoration;
          return d is BoxDecoration &&
              d.color == accent.withValues(alpha: 0.14);
        })
        .toList();
    expect(bubbles, hasLength(1));
    final shadow = (bubbles.single.decoration as BoxDecoration).boxShadow;
    expect(shadow, isNotNull);
    expect(shadow, hasLength(1));
    expect(
      shadow!.single.color,
      accent.withValues(alpha: 0.35),
    );
  });

  testWidgets('glow off leaves the plain tinted bubble', (tester) async {
    await pump(tester, Brightness.dark, glowEnabled: false);
    await tester.pumpAndSettle();
    final accent = Theme.of(
      tester.element(find.byType(CustomBottomNavBar)),
    ).colorScheme.primary;
    final bubbles = tester
        .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
        .where((w) {
          final d = w.decoration;
          return d is BoxDecoration &&
              d.color == accent.withValues(alpha: 0.14);
        })
        .toList();
    expect(bubbles, hasLength(1));
    expect(
      (bubbles.single.decoration as BoxDecoration).boxShadow,
      isNull,
    );
  });

  // Nuvio's nav-bar glass setting: with glass off the pill is a plain
  // translucent surface (dark #1C1C1E at 82%) instead of frosted glass.
  testWidgets('glass off renders a solid pill', (tester) async {
    const solid = Color(0xFF1C1C1E);
    await pump(tester, Brightness.dark, glassEnabled: false);
    await tester.pumpAndSettle();
    final solids = tester
        .widgetList<Container>(find.byType(Container))
        .where((c) => c.color == solid.withValues(alpha: 0.82))
        .toList();
    expect(solids, hasLength(1));
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('glass on has no solid pill surface', (tester) async {
    const solid = Color(0xFF1C1C1E);
    await pump(tester, Brightness.dark, glassEnabled: true);
    await tester.pumpAndSettle();
    final solids = tester
        .widgetList<Container>(find.byType(Container))
        .where((c) => c.color == solid.withValues(alpha: 0.82))
        .toList();
    expect(solids, isEmpty);
  });

  testWidgets('the pill is a stadium (34 pt radius)', (
    tester,
  ) async {
    await pump(tester, Brightness.dark);
    await tester.pumpAndSettle();
    // Zenith-style (user 2026-11-25): full stadium, the package
    // default — build 111's 24 pt rounded rectangle is superseded.
    // The package paints the selected bubble with this same radius,
    // so the two stay consistent.
    expect(
      tester
          .widget<LiquidGlassNavBar>(find.byType(LiquidGlassNavBar))
          .borderRadius,
      34.0,
    );
  });

  testWidgets('the fork glass pill renders in both dark and light mode', (
    tester,
  ) async {
    // v4: the pill is the fork's translucent frosted glass in both
    // brightnesses — never a solid bar, in dark mode or light. The
    // package renders its glass only on Impeller, but the widget itself
    // is in the tree either way; a theme-gated fallback would show up
    // here as its absence.
    for (final brightness in [Brightness.dark, Brightness.light]) {
      await pump(tester, brightness);
      await tester.pumpAndSettle();
      expect(
        find.byType(LiquidGlassNavBar),
        findsOneWidget,
        reason: 'glass pill under $brightness',
      );
    }
  });

  // Build 85: light Liquid Glass gets the package's clear (dark) glass.
  group('clear pill on light Liquid Glass', () {
    Future<void> pumpTheme(WidgetTester tester, ThemeData theme) =>
        tester.pumpWidget(
          MaterialApp(
            theme: theme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Stack(
                children: [
                  const SizedBox.expand(),
                  CustomBottomNavBar(currentIndex: 0, onTap: (_) {}),
                ],
              ),
            ),
          ),
        );

    ThemeData themed(Brightness brightness, {required bool glass}) => ThemeData(
      brightness: brightness,
      extensions: [RajaThemeExtension(isGlass: glass)],
    );

    Brightness barBrightness(WidgetTester tester) =>
        Theme.of(tester.element(find.byType(LiquidGlassNavBar))).brightness;

    testWidgets('light Liquid Glass: the bar is drawn as the dark glass, '
        'icons keep the light theme colours', (tester) async {
      final theme = themed(Brightness.light, glass: true);
      await pumpTheme(tester, theme);
      expect(tester.takeException(), isNull);
      expect(barBrightness(tester), Brightness.dark);
      final bar = tester.widget<LiquidGlassNavBar>(
        find.byType(LiquidGlassNavBar),
      );
      expect(bar.inactiveColor, theme.colorScheme.onSurfaceVariant);
      // Build 110 (user 2026-11-21 01:44): nav-follows-accent is back —
      // the selected tab wears the theme accent on the dark glass pill.
      expect(bar.activeColor, theme.colorScheme.primary);
      expect(bar.labelStyle?.shadows, isNotEmpty);
    });

    testWidgets('Frost (light) gets the clear glass too', (tester) async {
      // Build 109 (user 2026-11-21 00:46): Frost's pill was milky and
      // frosted; it now gets the same clear (dark) glass as light
      // Liquid Glass — pure liquid glass, not frosted.
      await pumpTheme(tester, themed(Brightness.light, glass: false));
      expect(barBrightness(tester), Brightness.dark);
      final bar = tester.widget<LiquidGlassNavBar>(
        find.byType(LiquidGlassNavBar),
      );
      expect(bar.labelStyle?.shadows, isNotEmpty);
    });

    testWidgets('dark Liquid Glass is untouched', (tester) async {
      await pumpTheme(tester, themed(Brightness.dark, glass: true));
      expect(barBrightness(tester), Brightness.dark);
      final bar = tester.widget<LiquidGlassNavBar>(
        find.byType(LiquidGlassNavBar),
      );
      // Zenith-style: unselected tabs are the content colour at 65%.
      expect(bar.inactiveColor, Colors.white.withValues(alpha: 0.65));
      expect(bar.labelStyle?.shadows, isNull);
    });

    testWidgets('the pill sits in the same place on Frost and on light '
        'Liquid Glass', (tester) async {
      // Both light themes get the clear glass now (build 109); the
      // geometry must not move between them.
      await pumpTheme(tester, themed(Brightness.light, glass: false));
      final frost = tester.getRect(find.byType(LiquidGlassNavBar));
      await pumpTheme(tester, themed(Brightness.light, glass: true));
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.byType(LiquidGlassNavBar)), frost);
    });
  });

  // b128 scroll-shrink (user 2026-12-05: "scroll down karte
  // navigation chota, upar pe AniBee ka tarha banado"): the pill
  // morphs 63 pt / insets 19 / labels into 52 pt / insets 60 /
  // icons-only, the selected icon in a soft accent bubble. Fuse
  // geometry: the expanded insets are Zenith's 19 pt gutter and the
  // bottom gap is 21 pt (not upstream's 16 / 20).
  group('scroll-shrink', () {
    test('navShrunkForScroll shrinks the moment downward scrolling '
        'begins', () {
      // At the very top, never shrunk — bounce/jitter ignored.
      expect(
        navShrunkForScroll(
          current: false,
          direction: ScrollDirection.reverse,
          pixels: 0,
        ),
        isFalse,
      );
      expect(
        navShrunkForScroll(
          current: false,
          direction: ScrollDirection.reverse,
          pixels: 8,
        ),
        isFalse,
      );
      // Past the threshold, downward means shrunk at once.
      expect(
        navShrunkForScroll(
          current: false,
          direction: ScrollDirection.reverse,
          pixels: 9,
        ),
        isTrue,
      );
      // Upward means expanded at once, wherever the page is.
      expect(
        navShrunkForScroll(
          current: true,
          direction: ScrollDirection.forward,
          pixels: 400,
        ),
        isFalse,
      );
      // Back near the top expands even without a direction.
      expect(
        navShrunkForScroll(
          current: true,
          direction: ScrollDirection.idle,
          pixels: 0,
        ),
        isFalse,
      );
      // No direction, mid-page: holds its state, no flicker.
      expect(
        navShrunkForScroll(
          current: true,
          direction: ScrollDirection.idle,
          pixels: 400,
        ),
        isTrue,
      );
      expect(
        navShrunkForScroll(
          current: false,
          direction: ScrollDirection.idle,
          pixels: 400,
        ),
        isFalse,
      );
    });

    test('the morph runs 19 -> 60 insets and 63 -> 52 height', () {
      expect(CustomBottomNavBar.expandedInsets, 19.0);
      expect(CustomBottomNavBar.shrunkInsets, 60.0);
      expect(CustomBottomNavBar.expandedPillHeight, 63.0);
      expect(CustomBottomNavBar.shrunkPillHeight, 52.0);
      expect(CustomBottomNavBar.insetsForShrink(0), 19.0);
      expect(CustomBottomNavBar.insetsForShrink(1), 60.0);
      expect(CustomBottomNavBar.insetsForShrink(0.5), 39.5);
      expect(CustomBottomNavBar.heightForShrink(0), 63.0);
      expect(CustomBottomNavBar.heightForShrink(1), 52.0);
      expect(CustomBottomNavBar.heightForShrink(0.5), 57.5);
      // Labels flip past the halfway point of the morph.
      expect(CustomBottomNavBar.shrunkAt(0.5), isFalse);
      expect(CustomBottomNavBar.shrunkAt(0.51), isTrue);
    });

    test('navPaddingBottomForInsets keeps the pill at the 21 pt gap', () {
      expect(CustomBottomNavBar.navPaddingBottomForInsets(19), 2.0);
      // Shrunk: the padding falls by exactly as much as the insets
      // rise, so padding + insets is still 21.
      expect(CustomBottomNavBar.navPaddingBottomForInsets(60), -39.0);
      expect(
        CustomBottomNavBar.navPaddingBottomForInsets(60) + 60,
        CustomBottomNavBar.targetBottomGap,
      );
    });

    test('b131: parked on Settings, the pill top stays below the screen '
        'even shrunk', () {
      // Parked bottom = padding + insets; top = bottom + height. Both
      // morph states must keep the top at/below the screen bottom.
      for (final (insets, height) in [
        (
          CustomBottomNavBar.expandedInsets,
          CustomBottomNavBar.expandedPillHeight,
        ),
        (CustomBottomNavBar.shrunkInsets, CustomBottomNavBar.shrunkPillHeight),
      ]) {
        final padding = CustomBottomNavBar.hiddenNavPaddingBottomFor(
          insets: insets,
          pillHeight: height,
        );
        expect(padding + insets + height, lessThanOrEqualTo(-24.0));
      }
    });

    testWidgets('shrunk: icons only, no labels, 52 pt tall', (tester) async {
      await pump(
        tester,
        Brightness.dark,
        shrunk: true,
        insets: CustomBottomNavBar.shrunkInsets,
        pillHeight: CustomBottomNavBar.shrunkPillHeight,
      );
      await tester.pumpAndSettle();
      for (final label in const [
        'Home',
        'Search',
        'Plugins',
        'Library',
        'Stremio',
      ]) {
        expect(find.text(label), findsNothing, reason: label);
      }
      expect(find.byIcon(ReiconFilledIcons.home), findsOneWidget);
      expect(find.byIcon(ReiconIcons.search), findsOneWidget);
      expect(find.byIcon(ReiconFilledIcons.puzzle), findsOneWidget);
      expect(find.byIcon(ReiconFilledIcons.library), findsOneWidget);
      // The fifth tab is the Stremio brand mark, not a Reicon grid.
      expect(find.byKey(const ValueKey('stremio-nav-icon')), findsOneWidget);
      expect(tester.getRect(find.byType(LiquidGlassNavBar)).height, 52.0);
    });

    testWidgets('shrunk: the selected icon sits in a soft accent '
        'bubble', (tester) async {
      await pump(
        tester,
        Brightness.dark,
        currentIndex: 2,
        shrunk: true,
        insets: CustomBottomNavBar.shrunkInsets,
        pillHeight: CustomBottomNavBar.shrunkPillHeight,
      );
      await tester.pumpAndSettle();
      final bar = tester.widget<LiquidGlassNavBar>(
        find.byType(LiquidGlassNavBar),
      );
      expect(bar.showLabels, isFalse);
      expect(
        bar.bubbleColor,
        Theme.of(tester.element(find.byType(CustomBottomNavBar)))
            .colorScheme
            .primary
            .withValues(alpha: 0.22),
      );
    });

    testWidgets('shrunk: tabs still tap', (tester) async {
      var tapped = -1;
      await pump(
        tester,
        Brightness.dark,
        onTap: (i) => tapped = i,
        shrunk: true,
        insets: CustomBottomNavBar.shrunkInsets,
        pillHeight: CustomBottomNavBar.shrunkPillHeight,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(ReiconFilledIcons.library));
      await tester.pumpAndSettle();
      expect(tapped, 3);
    });

    testWidgets('shrunk: the pill stays at the 21 pt gap on an '
        'iPhone-like safe area', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              padding: EdgeInsets.only(bottom: 34),
            ),
            child: Scaffold(
              body: Stack(
                children: [
                  const SizedBox.expand(),
                  Builder(
                    builder: (context) {
                      final mq = MediaQuery.of(context);
                      return MediaQuery(
                        data: mq.copyWith(
                          padding: mq.padding.copyWith(
                            bottom:
                                CustomBottomNavBar.navPaddingBottomForInsets(
                                  CustomBottomNavBar.shrunkInsets,
                                ),
                          ),
                        ),
                        child: CustomBottomNavBar(
                          currentIndex: 0,
                          onTap: (_) {},
                          shrunk: true,
                          insets: CustomBottomNavBar.shrunkInsets,
                          pillHeight: CustomBottomNavBar.shrunkPillHeight,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final positioned = tester
          .widgetList<Positioned>(find.byType(Positioned))
          .where((p) => p.left == 60.0 && p.right == 60.0 && p.height == null)
          .toList();
      expect(positioned, hasLength(1));
      expect(positioned.single.bottom, CustomBottomNavBar.targetBottomGap);
    });

    testWidgets('shrunk: the legacy fallback hides its labels too', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Stack(
              children: [
                const SizedBox.expand(),
                CustomBottomNavBar(
                  currentIndex: 0,
                  onTap: (_) {},
                  impellerSupported: false,
                  shrunk: true,
                  insets: CustomBottomNavBar.shrunkInsets,
                  pillHeight: CustomBottomNavBar.shrunkPillHeight,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsNothing);
      expect(find.byKey(const ValueKey('stremio-nav-icon')), findsOneWidget);
    });

    // Composition: the b128 shrink and Nuvio's label collapse run
    // together in the ADAPTIVE style, but the pill must not
    // double-shrink — the margin is the shrink margin (60, not
    // 60 + 30) and the height is the collapsed height (47, the
    // smaller of 52 and 47).
    testWidgets('shrunk + label-collapsed does not double-shrink',
        (tester) async {
      await pump(
        tester,
        Brightness.dark,
        labelFraction: 0.0,
        shrunk: true,
        insets: CustomBottomNavBar.shrunkInsets,
        pillHeight: CustomBottomNavBar.shrunkPillHeight,
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(LiquidGlassNavBar)).height, 47.0);
      final positioned = tester
          .widgetList<Positioned>(find.byType(Positioned))
          .where((p) => p.left == 60.0 && p.right == 60.0 && p.height == null)
          .toList();
      expect(positioned, hasLength(1));
      expect(positioned.single.bottom, CustomBottomNavBar.targetBottomGap);
    });
  });
}

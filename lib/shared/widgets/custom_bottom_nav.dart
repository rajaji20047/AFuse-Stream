import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:liquid_glass_bottom_nav/liquid_glass_bottom_nav.dart';
import 'package:reicons/reicons.dart';
import 'package:raja/core/icons/stremio_mark.dart';
import 'package:raja/core/utils/boot_trace.dart';
import 'package:raja/l10n/generated/app_localizations.dart';

/// The app's bottom navigation, built on the `liquid_glass_bottom_nav`
/// package (0.0.14): a floating frosted-glass pill with a physics sliding
/// bubble, drag-to-switch and haptics.
///
/// Four tabs use the Reicon icon font as plain [IconData] — Filled
/// (`ReiconFilledIcons.home/.puzzle/.library`), except Search which
/// is Outline (`ReiconIcons.search`, per M M 2026-11-14) — so the exact
/// same icons render on iOS and Android — the font is bundled in the app,
/// and the Stremio tab wears the brand mark ([StremioMarkIcon]) instead
/// of a font glyph, in the same size and colours.
/// no per-platform work, no asset files.
///
/// Build 110 (user 2026-11-21 01:44, 01:49–01:50): the selected tab is
/// a DARK bubble with the theme ACCENT icon and label — build 104's
/// nav-follows-accent, back on the new nav — and the pill is a rounded
/// rectangle (24 pt corners, slightly round, not a full stadium — build
/// 111, user 2026-11-21 04:03 "thoda round corner pe"). The pill wears
/// a thin NEUTRAL rim, no gold rim, no gold glow. The icons, labels,
/// routes and the liquid-glass material itself are exactly as they
/// were — the rim is a Positioned sibling around the package bar inside
/// [_NavPillRim], never inside the package.
/// Zenith-style bar (user 2026-11-25, from his Zenith recording): the
/// pill is a full STADIUM (34 pt corners, the package default), the side
/// gutter is 19 pt and the foot is 21 dp off the edge (Zenith's
/// sideMargin/bottomLift), and the selected tab wears a primary-tint
/// indicator (14% accent, not the build-109 dark bubble) that travels
/// on a ~1/3 s spring with one soft overshoot. Icons 28 dp, labels
/// 10 sp. What Zenith has that this bar does NOT copy: the mini-player
/// pill above the bar (Fuse has no audio mini-player) and the
/// scroll-collapse to a single inline tab (Fuse pages feed no scroll
/// into the bar) — both would need new wiring, not a restyle.
///
/// Nuvio's nav bar (user 2026-11-26, "Sirf itna implement kro" — the
/// functionality from the Nuvio description): the scroll-collapse IS
/// now wired — the shell feeds the active tab's vertical scroll into
/// [NavBarScrollState] and this bar's [labelFraction] (ADAPTIVE style:
/// labels hide on scroll down, return on scroll up; EXPANDED pins the
/// labels on, COMPACT pins them off), the selection bubble can wear
/// Nuvio's accent glow, the glass can be switched off for a plain
/// surface. The style/glow/glass/colour settings
/// live in [GeneralSettings] (Settings → Navigation bar) and the shell
/// passes them in here; the defaults keep the Zenith-style look exactly.
/// A Stack is the one wrapper that does not break the +15..+19 rule: the
/// package's root Positioned needs a Stack ancestor, and this Stack is
/// one (a Transform/Padding parent would throw "Incorrect use of
/// ParentDataWidget"). The legacy (non-Impeller) bar is not a floating
/// pill, so it keeps its plain return path.
///
/// The package renders its glass only on Impeller — on by default on iOS,
/// explicitly enabled in AndroidManifest.xml
/// (`io.flutter.embedding.android.EnableImpeller`). Where Impeller is
/// unavailable it falls back to a standard Material bar with the same
/// items. Pass [impellerSupported] false to force that fallback (tests).
///
/// The widget is a [Positioned] overlay: the shell must place it as a
/// direct child of a [Stack] (see [AppScaffold]), not as a Scaffold
/// bottomNavigationBar.
///
/// The package fork was also patched in b128 (see
/// packages/liquid_glass_bottom_nav/FORK.md) with `height` /
/// `showLabels` / `bubbleColor`, so the shell can morph the pill into
/// the shrunk icons-only state on scroll down, like AniBee's 0.2.39
/// nav (user 2026-12-05: "scroll down karte navigation chota, upar pe
/// AniBee ka tarha banado"). The shrink composes with the Nuvio label
/// collapse above — one geometry, never a double shrink (see the
/// package's `effectivePillHeight` / `horizontalMarginFor`).
class CustomBottomNavBar extends StatelessWidget {
  final int currentIndex;
  final void Function(int) onTap;

  /// The branch indices this pill shows, in display order — a subset
  /// of 0–5 when the user hid a button (Settings → Navigation bar).
  /// [currentIndex] and [onTap] are VISIBLE positions into this list,
  /// not branch indices: with Library hidden, position 3 is Browse
  /// (branch 4). The shell remaps both ways (see `nav_tabs.dart`).
  /// Defaults to all five tabs.
  final List<int> branchIndices;

  /// Forces the package's legacy Material fallback when false.
  final bool impellerSupported;

  /// Label visibility, 1 = labels fully shown, 0 = icons only. The
  /// shell animates this (ADAPTIVE: the scroll state; EXPANDED: 1;
  /// COMPACT: 0) so the rim below stays in sync with the pill.
  final double labelFraction;

  /// Accent glow under the selection bubble (Nuvio's nav-bar glow, on
  /// by default there).
  final bool glowEnabled;

  /// The pill's liquid-glass layer. Off is a plain translucent surface
  /// (Nuvio's non-glass fallback).
  final bool glassEnabled;

  /// Nuvio's compactSize (COMPACT style): 24 pt icons and a pill 8
  /// shorter at every fraction (55 expanded, 39 collapsed). The shell
  /// passes this from the nav-bar style; the pill's labels are already
  /// pinned off by [labelFraction] 0 for this style.
  final bool compactSize;

  /// Unselected-icon colour override (null = default: white 65% on dark
  /// glass, onSurfaceVariant on light). Nuvio's navBarDefaultIconColor.
  final Color? inactiveColorOverride;

  /// b128 scroll-shrink: true while the user is scrolling down (past
  /// the morph's halfway point) — labels hide and the selected icon
  /// sits in a soft accent bubble. The shell only runs the morph in
  /// the ADAPTIVE style, so EXPANDED / COMPACT stay pinned.
  final bool shrunk;

  /// The package side margin, animated 19 -> 60 by the shell as the
  /// pill shrinks (the pill narrows and stays centered). Defaults to
  /// the expanded 19 (Zenith's gutter).
  final double insets;

  /// The pill height, animated 63 -> 52 by the shell as it shrinks.
  /// The package draws the smaller of this and the [labelFraction]
  /// height, so the two collapses compose instead of stacking.
  final double pillHeight;

  const CustomBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.branchIndices = const [0, 1, 2, 3, 4],
    this.impellerSupported = true,
    this.labelFraction = 1.0,
    this.glowEnabled = true,
    this.glassEnabled = true,
    this.compactSize = false,
    this.inactiveColorOverride,
    this.shrunk = false,
    this.insets = _kBottomMargin,
    this.pillHeight = _kPillHeight,
  });

  /// The package insets: the side margin AND the bottom offset the
  /// package adds under the pill. Zenith-style (user 2026-11-25):
  /// 19, Zenith's sideMargin (Apple's 19 pt gutter) — build 111's 16
  /// (user 2026-11-21 04:07: "corner k side pe screen dikhe") is
  /// superseded. The bottom gap itself still comes from
  /// [targetBottomGap] via [navPaddingBottom], not from this value:
  /// the shell feeds padding.bottom = gap − insets, so the pill
  /// still lands 21 pt up.
  static const double _kBottomMargin = 19.0;

  /// The pill's EXPANDED height (63) — the clearance math below uses the
  /// tallest the pill gets; the collapsed pill is 47 (see
  /// [LiquidGlassNavBar.pillHeightFor]). The rim uses the live height,
  /// not this constant, so it stays on the pill's edge while it shrinks.
  static const double _kPillHeight = 63.0;

  /// b128 scroll-shrink: the compact pill height (AniBee's shrunk
  /// pill is 48 from 56; Fuse keeps its 63 -> 52 proportion).
  static const double shrunkPillHeight = 52.0;

  /// b128 scroll-shrink: the compact pill's side margin. At 60 on a
  /// 390 pt phone the pill is 270 wide — five icons-only tabs with
  /// room to breathe, centered. Under 360 pt the package halves it,
  /// as it does for the expanded margin.
  static const double shrunkInsets = 60.0;

  /// b128: the expanded pill's side margin (19, Zenith's gutter).
  static const double expandedInsets = _kBottomMargin;

  /// b128: the expanded pill's height (63).
  static const double expandedPillHeight = _kPillHeight;

  /// b128: the animated side margin for a morph position [shrinkT]
  /// (0 = expanded, 1 = shrunk).
  static double insetsForShrink(double shrinkT) =>
      lerpDouble(expandedInsets, shrunkInsets, shrinkT)!;

  /// b128: the animated pill height for a morph position [shrinkT].
  static double heightForShrink(double shrinkT) =>
      lerpDouble(expandedPillHeight, shrunkPillHeight, shrinkT)!;

  /// b128: labels hide and the soft accent bubble appears past the
  /// halfway point of the morph.
  static bool shrunkAt(double shrinkT) => shrinkT > 0.5;

  /// The pill's corner radius. Zenith-style (user 2026-11-25): 34 pt —
  /// the package default, a full stadium at the 63 pt pill height,
  /// the shape Zenith's pill has. Build 111's 24 pt (user 2026-11-21
  /// 04:03: "thoda round corner pe") is superseded. The package paints
  /// the selected bubble with this same radius, so the bubble follows
  /// it — one radius keeps pill and bubble consistent.
  static const double _kPillRadius = 34.0;

  /// How far the pill's bottom edge sits above the physical screen bottom
  /// — Zenith's spot (user 2026-11-25): 21 dp, Zenith's foot off the
  /// edge (bottomLift 6 + the 15 dp gesture inset). Build 109's 20 pt
  /// is superseded. The package positions the pill at
  /// `MediaQuery.padding.bottom + insets`, so the shell feeds it a
  /// bottom padding of [targetBottomGap] − [_kBottomMargin] (see
  /// [navPaddingBottom]).
  static const double targetBottomGap = 21.0;

  /// Breathing room between the pill top and the last content row.
  static const double _kContentBuffer = 12.0;

  /// Total bottom clearance content needs from the physical screen bottom:
  /// pill top (target gap + pill height) + breathing buffer. The shell
  /// reserves this (minus the real safe-area padding, which is already in
  /// the content's MediaQuery) so the last row clears the pill.
  static const double contentClearance =
      targetBottomGap + _kPillHeight + _kContentBuffer;

  /// The `padding.bottom` the package should see so the pill lands at
  /// [targetBottomGap] above the physical screen bottom. The package
  /// positions the pill at `MediaQuery.padding.bottom + insets`, so the
  /// padding must be [targetBottomGap] − [_kBottomMargin] (2): on iOS
  /// (real safe-area padding ~34) that LOWERS it, on Android (real ~0)
  /// it RAISES it — either way the pill lands 21 pt up. Build 109
  /// changed this from lower-only (the old 8 pt gap needed 0, which the
  /// real padding already covered on Android).
  ///
  /// Implemented as a [MediaQuery] override (see [AppScaffold]) — an
  /// [InheritedWidget], not a [RenderObjectWidget] — so the package's root
  /// [Positioned] still talks directly to the shell's [Stack]. A
  /// [Transform] or [Padding] wrapper here would put a render object
  /// between them and throw "Incorrect use of ParentDataWidget" on every
  /// frame — that is exactly what froze the app in +15..+19.
  static double navPaddingBottom(BuildContext context) {
    const needed = targetBottomGap - _kBottomMargin;
    return math.max(0.0, needed);
  }

  /// b128: the `padding.bottom` the shell feeds the package for a
  /// given [insets], so the pill keeps landing at [targetBottomGap]
  /// while the insets animate 19 -> 60 in the shrink morph — the
  /// package positions the pill at `padding.bottom + insets`, so the
  /// padding must fall by exactly as much as the insets rise. It goes
  /// negative when shrunk (21 − 60 = −39); a negative MediaQuery
  /// padding is fine, the package reads it only for its Positioned
  /// bottom (same as [hiddenNavPaddingBottom]).
  static double navPaddingBottomForInsets(double insets) =>
      targetBottomGap - insets;

  /// The `padding.bottom` the shell feeds the package on the Settings
  /// branch so the pill parks entirely below the screen bottom (build
  /// 90). The package positions the pill at
  /// `MediaQuery.padding.bottom + insets` from the bottom edge, so a
  /// NEGATIVE padding sinks the whole 63 px pill below the screen —
  /// invisible and untappable, but still mounted, so its State and
  /// glass layer stay warm and the return to a tab shows it in the
  /// first frame. That is the fix for the pre-87 gap (the pill was
  /// unmounted on Settings and only reappeared ~2 frames into the
  /// 360 ms slide back, his recording 6cc621ab...mp4) without putting
  /// the pill on Settings, which the user rejected in build 87
  /// ("Settings pe chhupa do"). Build 88 parked it ABOVE the screen
  /// top with a screen-tall padding, so it slid up out of view and
  /// down on the return; the user asked (2026-11-19, "upar janese
  /// accha neeche jaye") for the natural bottom-bar direction
  /// instead: sink DOWN below the bottom edge on the way in, rise UP
  /// from below on the way back. The value is exactly
  /// [contentClearance] negated, so the parked pill's top sits
  /// [contentClearance] − insets − pill height = 24 px below the
  /// screen bottom — the same breathing buffer the content keeps
  /// above it. A negative MediaQuery padding is fine: EdgeInsets
  /// carries it, and the package reads padding.bottom only for its
  /// Positioned bottom. An InheritedWidget override like
  /// [navPaddingBottom], so the package's root Positioned still talks
  /// directly to the shell's Stack (the +15..+19 freeze rule).
  static double hiddenNavPaddingBottom(BuildContext context) =>
      -contentClearance;

  /// One pill item for [branch] (0 Home, 1 Search, 2 Plugins,
  /// 3 Library, 4 Browse, 5 Settings). The icons, labels and ids are exactly the
  /// ones the hardcoded list used to carry — only the list itself is
  /// now built from [branchIndices], so a hidden tab simply has no item.
  static LiquidGlassNavItem _navItem(
    int branch,
    AppLocalizations localizations,
  ) {
    switch (branch) {
      case 0:
        return LiquidGlassNavItem(
          id: 'home',
          label: localizations.home,
          icon: ReiconFilledIcons.home,
        );
      case 1:
        return LiquidGlassNavItem(
          id: 'search',
          label: localizations.search,
          // Outline, not Filled — M M asked for the outline search icon
          // (2026-11-14); the other four tabs stay Filled.
          icon: ReiconIcons.search,
        );
      case 2:
        return const LiquidGlassNavItem(
          id: 'plugins',
          // Preview tab name (no l10n key for it): the user approved
          // "Plugins" — the Extensions screen (TojiX Repo + providers).
          label: 'Plugins',
          icon: ReiconFilledIcons.puzzle,
        );
      case 3:
        return LiquidGlassNavItem(
          id: 'library',
          label: localizations.library,
          icon: ReiconFilledIcons.library,
        );
      case 5:
        return LiquidGlassNavItem(
          id: 'settings',
          label: localizations.settings,
          // No Reicon gear in the vendored set: the Material gear,
          // the same icon the profile menu's Settings row uses.
          icon: Icons.settings,
        );
      case 4:
      default:
        return LiquidGlassNavItem(
          id: 'browse',
          // Preview tab name (no l10n key for it): the user asked for a
          // "Stremio" tab here in place of the Detail tab (v4) — the
          // world's movies, from TMDB when a key is set, the active
          // provider's home page otherwise. Renamed from "Browse"
          // (user 2026-11-26); the route stays '/browse'.
          label: 'Stremio',
          // The Stremio mark (user 2026-11-26), not the grid: the nav
          // package wraps iconWidget in the tab's IconTheme, so the mark
          // takes the same active/inactive colour and 28 dp size as the
          // other tabs, and the same 1.08 selection pop.
          iconWidget: Builder(
            builder: (context) {
              final iconTheme = IconTheme.of(context);
              return StremioMarkIcon(
                key: const ValueKey('stremio-nav-icon'),
                color: iconTheme.color ?? Colors.white,
                size: iconTheme.size ?? 28,
              );
            },
          ),
        );
    }
  }

  /// b131: the parked padding for the pill's CURRENT morph state.
  /// [hiddenNavPaddingBottom] assumed the expanded insets (19): parked
  /// bottom = -96 + 19, top 14 px below the screen. But b128's
  /// scroll-shrink also fired while scrolling Settings itself, growing
  /// insets to 60 — parked bottom rose to -36 and the 52 px pill's top
  /// peeked 16 px into view at the bottom edge (user 2026-12-12:
  /// "setting pe navigation glich", his recording shows the pill's top
  /// edge ghosting under the last rows). Parking must sink by the
  /// current insets + height, so the top stays below the screen in
  /// every morph state.
  static double hiddenNavPaddingBottomFor({
    required double insets,
    required double pillHeight,
  }) => -(insets + pillHeight + 24);

  @override
  Widget build(BuildContext context) {
    // v20+20 diagnostic: boot-trace marker (once per launch).
    BootTrace.markOnce('custombottomnav-build', 'CUSTOMBOTTOMNAV build start');
    final localizations = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    // Light Liquid Glass: the package paints its light-mode pill with a
    // 76% white fill, a 55% white border and full light intensity — a
    // milky, frosted pill (user 2026-11-19, build 83: "white mode pe
    // blurry hein crystal clear karo"). Its dark-mode pill is the clear
    // one (4% fill). The package picks between them from the theme's
    // brightness alone, so on light Liquid Glass it is handed a dark
    // brightness and draws the same clear glass. Colours of the icons and
    // labels are passed in below and do not come from this theme. Theme
    // is not a layout widget: the bar's Positioned still talks to the
    // Stack directly.
    final clearGlass = clearNavGlassFor(theme);
    final fraction = labelFraction.clamp(0.0, 1.0);
    final bar = LiquidGlassNavBar(
      items: [
        for (final branch in branchIndices) _navItem(branch, localizations),
      ],
      selectedIndex: currentIndex,
      onTap: onTap,
      impellerSupported: impellerSupported,
      // Nuvio's nav-bar settings, from the shell (Settings →
      // Navigation bar). The defaults are the Zenith-style look.
      labelFraction: fraction,
      glowEnabled: glowEnabled,
      glassEnabled: glassEnabled,
      compactSize: compactSize,
      // The package insets (Zenith-style: 19 — the side margin, so the
      // screen shows beside the corners). Animated 19 -> 60 by the
      // shell in the b128 shrink morph.
      insets: insets,
      // b128 scroll-shrink: the pill narrows and shortens, labels
      // hide past the morph's halfway point, and the selected icon
      // sits in a soft accent bubble — the AniBee 0.2.39 look. The
      // package composes [pillHeight] with the label fraction (the
      // smaller height wins), so this never double-shrinks against
      // the Nuvio collapse. Not shrunk, the bubble keeps Fuse's
      // Zenith-style 14% accent tint (the package default here).
      height: pillHeight,
      showLabels: !shrunk,
      bubbleColor:
          shrunk ? colorScheme.primary.withValues(alpha: 0.22) : null,
      // A full stadium at the 63 pt pill (Zenith-style: 34 pt — the
      // package default, superseding build 111's 24 pt).
      borderRadius: _kPillRadius,
      // Build 110 (user 2026-11-21 01:44): the selected tab wears the
      // theme ACCENT again — build 104's nav-follows-accent, back on
      // the new nav (green accent → green icon, gold → gold, blue →
      // blue). Zenith-style (user 2026-11-25): the bubble behind it is
      // the same accent at 14% now, not the build-109 dark bubble.
      // `colorScheme.primary` IS the user's accent (app_theme.dart).
      activeColor: colorScheme.primary,
      // Zenith-style (user 2026-11-25): unselected tabs are the content
      // colour at 65% — white on dark glass, onSurfaceVariant on light.
      // Build 110's warm grey (0xFF9D9A92) is superseded. The icon
      // colour override (Settings → Navigation bar) replaces this.
      inactiveColor:
          inactiveColorOverride ??
          (theme.brightness == Brightness.dark
              ? Colors.white.withValues(alpha: 0.65)
              : colorScheme.onSurfaceVariant),
      // Zenith-style: 28 dp icons, 10 sp labels (Zenith's tabLabelStyle).
      iconSize: 28,
      labelStyle: TextStyle(
        fontSize: 10,
        letterSpacing: 0.5,
        fontWeight: FontWeight.w600,
        // Clear glass over a poster: a soft light halo keeps the dark
        // label readable without tinting the pill.
        shadows: clearGlass
            ? const [Shadow(color: Color(0xCCFFFFFF), blurRadius: 4)]
            : null,
      ),
    );
    if (!clearGlass) {
      return _rimTreatment(bar, fraction, compactSize, pillHeight, insets);
    }
    return _rimTreatment(
      Theme(
        data: theme.copyWith(brightness: Brightness.dark),
        child: bar,
      ),
      fraction,
      compactSize,
      pillHeight,
      insets,
    );
  }

  /// The thin neutral rim around the floating pill (build 109): the
  /// reference app has no gold rim and no gold glow, so the old
  /// accent-coloured rim + glow are gone. The legacy (non-Impeller) bar
  /// is not a floating pill, so it keeps its plain return path.
  Widget _rimTreatment(
    Widget bar,
    double labelFraction,
    bool compactSize,
    double pillHeight,
    double insets,
  ) {
    if (!impellerSupported) return bar;
    return _NavPillRim(
      bar: bar,
      labelFraction: labelFraction,
      compactSize: compactSize,
      pillHeight: pillHeight,
      insets: insets,
    );
  }
}

/// The thin neutral rim around the floating dock.
///
/// A separate widget (not inline in [CustomBottomNavBar.build]) so its
/// build reads the tweened [MediaQuery] padding itself: the shell feeds
/// the pill a padding that glides from
/// [CustomBottomNavBar.navPaddingBottomForInsets] to
/// [CustomBottomNavBar.hiddenNavPaddingBottomFor] on the Settings
/// branch. This widget is a MediaQuery dependent, so it rebuilds on
/// every frame of the glide and the rim sinks with the pill instead of
/// lingering where it was.
///
/// Children, in paint order: the package bar itself (icons, labels,
/// glass — untouched), then the rim (above the glass so it reads on
/// light themes too; 1 px at the pill's exact edge, so it never touches
/// the icons or labels inside). IgnorePointer, so taps still land on
/// the bar.
class _NavPillRim extends StatelessWidget {
  const _NavPillRim({
    required this.bar,
    required this.labelFraction,
    required this.compactSize,
    required this.pillHeight,
    required this.insets,
  });

  final Widget bar;

  /// The label fraction the pill is drawn at — the rim narrows with
  /// the pill as the labels collapse, yielding to the shrink margin
  /// as the morph takes over (same formula as the package).
  final double labelFraction;

  /// Nuvio's compactSize — the rim is 8 shorter with it, like the pill.
  final bool compactSize;

  /// The shrink-morph pill height this frame (63 expanded, 52 shrunk).
  /// The rim draws the package's effective height — the smaller of
  /// this and the [labelFraction] height — so it tracks both
  /// collapses, not a fixed 63.
  final double pillHeight;

  /// The pill side margin this frame (19 expanded, 60 shrunk).
  final double insets;

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    // The package's side margin, from the same composition formula
    // the package itself uses — insets (halved under 360 px) plus the
    // label-collapse narrowing, which yields as the shrink margin
    // grows, so the rim stays on the pill's edge in both collapses.
    final horizontalMargin = LiquidGlassNavBar.horizontalMarginFor(
      insets: insets,
      height: pillHeight,
      labelFraction: labelFraction,
      screenWidth: screenWidth,
    );
    // The shell's park tween drives padding.bottom, so the rim sinks
    // with the pill instead of lingering where it was.
    final edgePadding = MediaQuery.paddingOf(context).bottom;
    return Positioned.fill(
      child: Stack(
        children: [
          // The package bar itself — icons, labels, glass unchanged.
          bar,
          // Thin neutral rim on the pill's exact outline. White at low
          // alpha: the pill is dark glass in every theme now (light
          // themes get the clear dark glass — see [clearNavGlassFor]),
          // so a white rim reads on all of them. The old accent rim
          // (gold on the default accent) is gone — the reference app
          // has no coloured rim.
          Positioned(
            left: horizontalMargin,
            right: horizontalMargin,
            bottom: edgePadding + insets,
            // The live pill height — the smaller of the shrink-morph
            // height (63 -> 52) and the label-fraction height (63
            // expanded, 47 collapsed; 55 / 39 compact), exactly as
            // the package draws it. A fixed 63 here would outline a
            // taller box than the shrunken pill.
            height: LiquidGlassNavBar.effectivePillHeight(
              height: pillHeight,
              labelFraction: labelFraction,
              compactSize: compactSize,
            ),
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(
                    CustomBottomNavBar._kPillRadius,
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.18),
                    width: 1,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Whether the nav pill must be forced onto the package's clear (dark)
/// glass: on every LIGHT theme. Liquid Glass light was the first (build
/// 85); Frost (build 109, user 2026-11-21 00:46: "nav blurry/milky on
/// Frost — pure liquid glass, clear not frosted") is the only other
/// light theme — Arena Gold / Midnight / Obsidian are dark-only — so a
/// plain brightness check covers both without a new theme flag. Dark
/// themes are already clear.
bool clearNavGlassFor(ThemeData theme) => theme.brightness == Brightness.light;

/// Scroll-shrink decision (pure — unit-tested). b128, ported from
/// AniBee's `navShrunkForScroll` (0.2.39, phone-approved): shrink
/// IMMEDIATELY when downward (reverse) scrolling begins — the only
/// threshold is a few px past the top, just enough to ignore
/// bounce/jitter at pixels ~0 — and expand immediately on forward
/// scroll or back near the top. The decision is direction-based, so it
/// cannot flicker mid-scroll.
bool navShrunkForScroll({
  required bool current,
  required ScrollDirection direction,
  required double pixels,
}) {
  if (pixels <= 8) return false;
  if (direction == ScrollDirection.reverse) return true;
  if (direction == ScrollDirection.forward) return false;
  return current;
}

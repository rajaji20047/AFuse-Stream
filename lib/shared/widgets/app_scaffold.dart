import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:raja/core/providers/device_info_provider.dart';
import 'package:raja/core/router/nav_tabs.dart';
import 'package:raja/core/utils/boot_trace.dart';
import 'package:raja/core/utils/layout_constants.dart';
import 'package:raja/core/utils/motion.dart';
import 'package:raja/core/utils/responsive_breakpoints.dart';
import 'package:raja/shared/widgets/custom_bottom_nav.dart';
import 'package:raja/shared/widgets/app_sidebar.dart';
import 'package:raja/shared/widgets/nav_bar_retap_provider.dart';
import 'package:raja/shared/widgets/nav_bar_scroll_state.dart';

import 'package:raja/l10n/generated/app_localizations.dart';

import '../../features/settings/presentation/general_settings_provider.dart';
import 'loading_indicator.dart';

/// The shell's television cursor layer.
///
/// Named because there is more than one [MouseRegion] in the shell - the
/// sidebar's dock magnification and every InkWell add their own - and a test
/// asking "what is the cursor right now" has to be able to say which one it
/// means.
@visibleForTesting
const Key kTvCursorRegionKey = Key('app-scaffold-tv-cursor');

class AppScaffold extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;
  const AppScaffold({super.key, required this.navigationShell});

  @override
  ConsumerState<AppScaffold> createState() => _AppScaffoldState();
}

class _AppScaffoldState extends ConsumerState<AppScaffold>
    with TickerProviderStateMixin {
  // The last tab branch (0-4) the shell was on. The pill is parked
  // off-screen on the Settings branch (build 88), and the package has
  // no "no selection" state: passing 5 slides its highlight capsule
  // off the bar's right edge (a gold sliver at the screen edge). So
  // on branch 5 the pill keeps highlighting the tab the user came
  // from — the honest "where you were" state — and the capsule never
  // moves while on Settings. Updated in build whenever the shell is
  // on a tab branch (covers pill taps, the Settings gear and the
  // back button alike); a plain field, no setState, no rebuild loop.
  int _lastTabIndex = 0;

  /// A hidden-tab redirect is already queued for this frame (see
  /// [build]): without it every build while stranded would queue
  /// another post-frame `goBranch` for the same destination.
  bool _hiddenRedirectPending = false;

  /// b128 scroll-shrink nav: true while the user is scrolling down a
  /// tab page (compact icons-only pill), false at the top or scrolling
  /// up (wide pill with labels) — the AniBee 0.2.39 behaviour (user
  /// 2026-12-05: "scroll down karte navigation chota, upar pe AniBee
  /// ka tarha banado"). Mobile only; the TV/tablet branch uses the
  /// sidebar, not the pill. In Fuse it composes with the nav-bar
  /// style: the morph runs in the ADAPTIVE style (the default), while
  /// EXPANDED / COMPACT keep their pinned geometry (see [build]).
  bool _navShrunk = false;

  /// Last user scroll direction seen (AniBee 0.2.39): a
  /// UserScrollNotification fires only on direction CHANGE and before
  /// pixels move, so a continuous drag from the very top reports
  /// reverse at pixels ~0 and then goes silent. Remembering the
  /// direction lets ScrollUpdateNotification evaluate the shrink the
  /// moment the page actually moves past the threshold — shrink starts
  /// with the scroll, no dead zone.
  ScrollDirection _lastScrollDirection = ScrollDirection.idle;

  /// The last branch index seen in build, for the b128 re-expand on
  /// tab change (see build). Plain field, same pattern as
  /// [_lastTabIndex].
  int _lastBranchIndex = 0;

  // Owned here so the content-area LEFT key handler can focus them directly,
  // crossing the Branch Navigator's FocusScope boundary. Count comes from
  // [kSidebarDestinationCount] in app_sidebar.dart — single source of truth.
  late final List<FocusNode> _sidebarNodes = List.generate(
    kSidebarDestinationCount,
    (i) => FocusNode(debugLabel: 'sidebar_$i'),
  );

  /// The shell content. The branch-switch animation (tab cross-fade,
  /// Settings slide) lives in the shell's branch container,
  /// `BranchCrossFade` (see `AppShellRouteData.$navigatorContainerBuilder`),
  /// so the shell itself is never moved or remounted here.
  Widget _branchTransition() => widget.navigationShell;

  /// How long a pointer may sit still on a television before the cursor goes.
  ///
  /// Android TV boxes and Fire sticks report a pointer whether or not one is
  /// attached, and trackpad remotes move a real one, so a stationary arrow
  /// parked mid-screen is reachable on shipping hardware. Netflix, Prime Video
  /// and YouTube all take it away after roughly this long; so does Android
  /// TV's own launcher.
  static const Duration kTvCursorIdleTimeout = Duration(seconds: 3);

  /// Runs between the last pointer activity and the cursor going away.
  Timer? _cursorIdleTimer;

  /// Whether [kTvCursorIdleTimeout] has elapsed with the pointer still. Only
  /// ever true while [_cursorAutoHide] is true.
  bool _cursorHidden = false;

  /// Nuvio's ADAPTIVE nav-bar scroll state: the active tab's vertical
  /// scroll collapses the bar's labels (see [_onScrollNotification]).
  /// One state for the whole tab host, like Nuvio's. A branch change
  /// re-expands it together with the b128 shrink (see [build]).
  final NavBarScrollState _navBarScrollState = NavBarScrollState();

  /// Whether the cursor clock may run at all this frame. Written by [build],
  /// read by the pointer handlers and by the timer, so a stand-down also stops
  /// a clock that is already ticking. See [_setCursorAutoHide].
  bool _cursorAutoHide = false;

  /// Where the pointer was when the clock was last re-armed.
  ///
  /// Motion is what counts: a hover is re-delivered at an unchanged position
  /// when the widget under a *stationary* pointer changes, and a ten-foot home
  /// screen is carousels animating under it. Without this the clock would be
  /// re-armed forever and the cursor would never go. The player learned the
  /// same lesson - see `_onHover` in vlc_player_controls.dart.
  Offset? _pointerAt;

  @override
  void dispose() {
    _cursorIdleTimer?.cancel();
    _navBarScrollState.dispose();
    for (final n in _sidebarNodes) {
      n.dispose();
    }
    super.dispose();
  }

  /// Every pointer event means the same two things: the focus highlight is no
  /// longer the thing being driven, and the cursor is in use.
  void _onPointerDown(PointerDownEvent event) {
    _pointerIsDriving();
    // A press is activity even when the pointer did not travel to get here, so
    // this one does not go through the motion filter: a click without a nudge
    // has to bring the cursor back.
    _pointerAt = event.position;
    _wakeCursor();
  }

  /// A pointer appearing at all - the box reporting a mouse at launch, or the
  /// viewer brushing a trackpad remote - starts the clock too. Without this an
  /// arrow that arrives and is never touched again would sit there for good,
  /// which is the exact thing this exists to stop.
  void _onPointerEnter(PointerEnterEvent event) {
    _pointerAt = event.position;
    _wakeCursor();
  }

  void _onPointerHover(PointerHoverEvent event) {
    _pointerIsDriving();
    _pointerMoved(event);
  }

  /// A drag: the press that started it already said who is driving, so this
  /// one only feeds the cursor clock. Which also keeps a touch device, where
  /// every scroll is a stream of these, exactly as cheap as it was before.
  void _onPointerMove(PointerMoveEvent event) => _pointerMoved(event);

  void _pointerMoved(PointerEvent event) {
    if (event.position == _pointerAt) return; // see [_pointerAt]
    _pointerAt = event.position;
    _wakeCursor();
  }

  void _pointerIsDriving() {
    ref.read<DpadActiveNotifier>(isDpadActiveProvider.notifier).set(false);
  }

  /// Shows the cursor now and starts the clock that will take it away.
  void _wakeCursor() {
    if (!_cursorAutoHide) return;
    if (_cursorHidden) {
      setState(() => _cursorHidden = false);
    }
    _cursorIdleTimer?.cancel();
    _cursorIdleTimer = Timer(kTvCursorIdleTimeout, _hideCursor);
  }

  void _hideCursor() {
    if (!mounted || !_cursorAutoHide || _cursorHidden) return;
    setState(() => _cursorHidden = true);
  }

  /// Latches whether the cursor clock may run, and puts the cursor back the
  /// instant it may not.
  ///
  /// Two things can forbid it. Off a television there is a real mouse on a
  /// desk and no OS hides that; and while another route sits on top of the
  /// shell the cursor belongs to whatever is up there. The player is the case
  /// that matters: it is a top-level route with a cursor auto-hide of its own
  /// (vlc_player_controls.dart, `MouseCursor.defer` while the bars are up),
  /// and a `defer` from an inner region resolves to whatever an outer one
  /// asks for - so a shell still holding `SystemMouseCursors.none` would hide
  /// the pointer out from under the player's visible chrome. Standing down
  /// here means the two can never disagree.
  void _setCursorAutoHide(bool value) {
    _cursorAutoHide = value;
    if (value) return;
    _cursorIdleTimer?.cancel();
    _cursorIdleTimer = null;
    _cursorHidden = false;
  }

  void _onItemTapped(int index, BuildContext context) {
    final isRetap = index == widget.navigationShell.currentIndex;
    if (isRetap) {
      // Re-tapping the tab already on: Nuvio scrolls that tab to the top
      // (Search also focuses its field). The tab screens listen for their
      // own index on [navBarRetapProvider]; Library and Plugins have no
      // scroll controller of their own, so their re-tap is a no-op (like
      // Nuvio's Downloads tab).
      ref.read(navBarRetapProvider.notifier).request(index);
    }
    widget.navigationShell.goBranch(
      index,
      initialLocation: isRetap,
    );
  }

  /// The tab pages' vertical scroll drives both collapse mechanisms:
  /// Nuvio's ADAPTIVE label state and the b128 scroll-shrink morph.
  /// Horizontal rows never shrink the nav; pushed routes (Detail,
  /// player) sit outside this listener's subtree, so their scrolling
  /// cannot affect the pill. Never consumes the notification.
  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    // b131: never shrink (or collapse) on Settings — the pill is
    // parked off-screen there, and shrinking it while parked raised
    // its top edge into view at the bottom (see
    // [CustomBottomNavBar.hiddenNavPaddingBottomFor]).
    if (widget.navigationShell.currentIndex == 5) return false;
    // Nuvio's ADAPTIVE scroll feed: only the outermost vertical
    // scrollable counts (depth 0) — the horizontal carousels and
    // nested lists must not collapse the labels — and only while the
    // style is ADAPTIVE.
    if (notification is ScrollUpdateNotification &&
        notification.depth == 0 &&
        ref.read(generalSettingsProvider).navBarStyle ==
            NavBarStyle.adaptive) {
      _navBarScrollState.onScrollDelta(notification.scrollDelta ?? 0.0);
    }
    // b128 scroll-shrink: direction-based, immediate (see
    // [navShrunkForScroll]). Tracked in every style; [build] only
    // runs the morph in ADAPTIVE, so EXPANDED / COMPACT stay pinned.
    bool next = _navShrunk;
    if (notification is UserScrollNotification) {
      _lastScrollDirection = notification.direction;
      next = navShrunkForScroll(
        current: _navShrunk,
        direction: notification.direction,
        pixels: notification.metrics.pixels,
      );
    } else if (notification is ScrollUpdateNotification) {
      next = navShrunkForScroll(
        current: _navShrunk,
        direction: _lastScrollDirection,
        pixels: notification.metrics.pixels,
      );
    }
    if (next != _navShrunk) {
      setState(() => _navShrunk = next);
    }
    return false; // let the notification keep bubbling.
  }

  int _getRouteIndex(String route) {
    // Raja nav (approved design preview): Home 0 / Search 1 /
    // Plugins 2 / Library 3 / Browse 4; Settings is branch 5.
    // (Explore is no longer a branch, so there is no '/explore' case;
    // '/detail' was replaced by '/browse' in v4.)
    switch (route) {
      case '/home':
        return 0;
      case '/search':
        return 1;
      case '/extensions':
        return 2;
      case '/library':
        return 3;
      case '/browse':
        return 4;
      case '/settings':
        return 5;
      default:
        return 0;
    }
  }

  // Intercepts D-pad LEFT only when the currently focused widget has no
  // focusable neighbour to the left in its own row within the content area. In
  // that case we explicitly focus the sidebar item (different FocusScope, so
  // directional traversal can't bridge it on its own). Otherwise we let the
  // event continue so normal in-row navigation works.
  KeyEventResult _onContentKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey != LogicalKeyboardKey.arrowLeft) {
      return KeyEventResult.ignored;
    }
    final primary = FocusManager.instance.primaryFocus;
    if (primary == null) return KeyEventResult.ignored;

    final moved =
        _leftStaysInContent(primary) &&
        primary.focusInDirection(TraversalDirection.left);
    if (moved) {
      return KeyEventResult.handled;
    }
    // No focusable to the left in this scope — fall back to sidebar. Bail
    // back to ignored if the target node is out of range or unfocusable so
    // we don't silently swallow the Left key when focus can't move.
    final idx = widget.navigationShell.currentIndex;
    if (idx < 0 || idx >= _sidebarNodes.length) {
      return KeyEventResult.ignored;
    }
    final target = _sidebarNodes[idx];
    if (!target.canRequestFocus) {
      return KeyEventResult.ignored;
    }
    target.requestFocus();
    return KeyEventResult.handled;
  }

  // Whether Left from [node] should stay in the content: something focusable
  // sits to its left in its own row, the band Flutter's directional search
  // tries first. With nothing there the search takes the nearest node in any
  // row - from the middle of Home without a provider, the header's arrows -
  // where Left on a remote means the sidebar. A scope that holds focus itself
  // (a page that has not focused anything yet) is left to the search.
  static bool _leftStaysInContent(FocusNode node) {
    final scope = node.nearestScope;
    if (node is FocusScopeNode || scope == null) return true;
    final rect = node.rect;
    final row = Rect.fromLTRB(
      -double.infinity,
      rect.top,
      double.infinity,
      rect.bottom,
    );
    return scope.traversalDescendants.any(
      (other) =>
          other != node &&
          other.rect != rect &&
          other.rect.center.dx <= rect.left &&
          !other.rect.intersect(row).isEmpty,
    );
  }

  @override
  Widget build(BuildContext context) {
    // v20+20 diagnostic: boot-trace marker (once per launch).
    BootTrace.markOnce('appscaffold-build', 'APPSCAFFOLD build start');
    final deviceProfileAsync = ref.watch(deviceProfileProvider);
    final defaultHome = ref.watch(
      generalSettingsProvider.select((s) => s.defaultHomeScreen),
    );
    // Nuvio's nav-bar settings (Settings → Navigation bar): style,
    // glow, glass and the icon-colour override. Watched whole
    // — a style change restyles the bar without an app restart.
    final navSettings = ref.watch(generalSettingsProvider);
    // Which nav buttons are shown (Settings → Navigation bar), and
    // the branch ↔ visible-position remap for this frame.
    final hiddenNavTabs = navSettings.hiddenNavTabs;
    final visibleBranches = visibleNavBranches(hiddenNavTabs);
    final firstVisibleBranch = visibleBranches.first;
    // Settings as a nav button is opt-in (Settings → Navigation bar,
    // off by default): when on, branch 5 rides at the END of the
    // pill and the rail, after the five tabs. The tab-only lists
    // above stay 0–4 — the redirect, the default-home fallback and
    // the last-tab protection only ever land on a tab, never on
    // Settings (a page, not a tab).
    final navBranches = <int>[
      ...visibleBranches,
      // Branch 5 is Settings (AppShellRouteData.settingsBranchIndex;
      // the literal matches this file's existing 5s — app_router
      // already imports this scaffold, so the constant is not
      // imported here).
      if (navSettings.showSettingsInNavBar) 5,
    ];
    // A default home whose button is hidden falls back to the first
    // visible tab instead of landing on a button-less tab.
    final defaultIndex = _getRouteIndex(
      effectiveDefaultHomeRoute(defaultHome, hiddenNavTabs),
    );
    final isAtDefaultHome = widget.navigationShell.currentIndex == defaultIndex;
    // The active tab was hidden while on it (toggled in Settings):
    // redirect to the first visible tab — otherwise the user is
    // stranded on a tab with no button. Post-frame, once per hide:
    // goBranch rebuilds the shell and the condition clears itself.
    final currentBranch = widget.navigationShell.currentIndex;
    if (currentBranch < 5 &&
        !visibleBranches.contains(currentBranch) &&
        !_hiddenRedirectPending) {
      _hiddenRedirectPending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _hiddenRedirectPending = false;
        if (!mounted) return;
        // Re-check at fire time: the user may have moved to a visible
        // tab (or unhidden the tab) in the meantime.
        final branch = widget.navigationShell.currentIndex;
        if (branch < 5 &&
            !visibleNavBranches(
              ref.read(generalSettingsProvider).hiddenNavTabs,
            ).contains(branch)) {
          widget.navigationShell.goBranch(firstVisibleBranch);
        }
      });
    }

    return deviceProfileAsync.when(
      data: (profile) {
        // `isCurrent` is a dependency, so pushing or popping the player route
        // rebuilds this and flips the clock with it.
        _setCursorAutoHide(
          profile.isTv && (ModalRoute.of(context)?.isCurrent ?? true),
        );

        if (profile.isTv || context.isTabletOrLarger) {
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, result) {
              if (isAtDefaultHome) {
                // Nothing is left to go back to. The shell's own route has
                // nowhere to pop to, so an unhandled back press is a button
                // that does nothing — the most common "the app is stuck"
                // report on a television. Leave the app instead.
                SystemNavigator.pop();
              } else {
                widget.navigationShell.goBranch(defaultIndex);
              }
            },
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: _onPointerDown,
              onPointerHover: _onPointerHover,
              onPointerMove: _onPointerMove,
              child: MouseRegion(
                key: kTvCursorRegionKey,
                // Not opaque: `deferToChild` adds no hit target of its own, so
                // taking the cursor away cannot take a tap away with it.
                opaque: false,
                onEnter: _onPointerEnter,
                // Present in every frame, cursor value or not. Putting the
                // MouseRegion into the tree only when it has something to say
                // would remount the branch Navigator under it and throw away
                // the scroll position of every screen in the shell.
                cursor: _cursorHidden
                    ? SystemMouseCursors.none
                    : MouseCursor.defer,
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: (node, event) {
                    if (event is KeyDownEvent) {
                      final key = event.logicalKey;
                      if (key == LogicalKeyboardKey.arrowDown ||
                          key == LogicalKeyboardKey.arrowUp ||
                          key == LogicalKeyboardKey.arrowLeft ||
                          key == LogicalKeyboardKey.arrowRight ||
                          key == LogicalKeyboardKey.enter ||
                          key == LogicalKeyboardKey.select ||
                          key == LogicalKeyboardKey.space ||
                          key == LogicalKeyboardKey.tab) {
                        ref
                            .read<DpadActiveNotifier>(
                              isDpadActiveProvider.notifier,
                            )
                            .set(true);
                      }
                    }
                    return KeyEventResult.ignored;
                  },
                  child: Material(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    child: SafeArea(
                      bottom: false,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          // Content in its own traversal group, positioned first (bottom layer)
                          Positioned.fill(
                            child: Padding(
                              padding: const EdgeInsets.only(
                                left: LayoutConstants.sidebarWidthCompact,
                              ),
                              child: FocusTraversalGroup(
                                policy: WidgetOrderTraversalPolicy(),
                                child: Focus(
                                  canRequestFocus: false,
                                  skipTraversal: true,
                                  onKeyEvent: _onContentKeyEvent,
                                  child: _branchTransition(),
                                ),
                              ),
                            ),
                          ),
                          // Sidebar in its own traversal group, positioned second (top layer)
                          Positioned(
                            left: 0,
                            top: 0,
                            bottom: 0,
                            width: LayoutConstants.sidebarWidthCompact,
                            child: FocusTraversalGroup(
                              policy: WidgetOrderTraversalPolicy(),
                              child: AppSidebar(
                                currentIndex:
                                    widget.navigationShell.currentIndex,
                                onItemTapped: (int index) =>
                                    _onItemTapped(index, context),
                                visibleBranches: navBranches,
                                // One node per VISIBLE branch, in display
                                // order — the rail's own list is indexed
                                // by visible position, while _sidebarNodes
                                // stays indexed by branch.
                                focusNodes: [
                                  for (final branch in navBranches)
                                    _sidebarNodes[branch],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        // Mobile uses Bottom Navigation
        final mq = MediaQuery.of(context);
        // Build 88: the pill is hidden on the Settings branch again
        // (user 2026-11-19: "Settings pe chhupa do") — but it NEVER
        // leaves the tree. Build 87 kept it on screen on all six
        // branches to fix the seconds-long gap on the return; the user
        // did not want it on Settings at all. The gap itself was the
        // re-insertion: the pill was destroyed on Settings and rebuilt
        // on the return (its glass layer re-rendering), so it only
        // appeared ~2 frames into the 360 ms slide (his recording,
        // 6cc621ab...mp4: Home visible with a black strip where the
        // pill belongs, pill back ~0.2 s later). Now the pill stays
        // mounted on every branch and is parked off-screen on Settings
        // (see hiddenNavPaddingBottom): the visibility flips in the
        // same build as the branch change, so there is no gap in
        // either direction and nothing to re-init. MediaQuery is an
        // InheritedWidget, so the package's root Positioned still
        // talks directly to this Stack — no Transform/Padding wrapper
        // (the +15..+19 freeze rule). The highlight stays on the last
        // tab while on Settings (see _lastTabIndex): the package has
        // no "no selection" state.
        final currentIndex = widget.navigationShell.currentIndex;
        final onSettings = currentIndex == 5;
        if (currentIndex < 5 && visibleBranches.contains(currentIndex)) {
          _lastTabIndex = currentIndex;
        }
        // b128: a branch change (including back from Settings)
        // re-expands the pill — the new tab starts at its own scroll
        // position and the listener re-shrinks it on the next downward
        // scroll. Plain field assignments in build, same pattern as
        // _lastTabIndex: the nav below reads them in this same build.
        // The label state re-expands post-frame: notifying its
        // ValueListenableBuilder from inside build would setState
        // during build. The stale scroll direction is dropped too, so
        // a layout ScrollUpdate on the new tab cannot re-shrink the
        // pill without a fresh user scroll.
        if (currentIndex != _lastBranchIndex) {
          _lastBranchIndex = currentIndex;
          _navShrunk = false;
          _lastScrollDirection = ScrollDirection.idle;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _navBarScrollState.expand();
          });
        }
        // Pill positions are visible positions, not branches: with a
        // tab hidden, position 3 is Browse, not Library.
        final pillBranch = currentIndex < 5 ? currentIndex : _lastTabIndex;
        final pillIndex =
            branchToVisiblePosition(pillBranch, hiddenNavTabs) ??
            branchToVisiblePosition(_lastTabIndex, hiddenNavTabs) ??
            0;
        // Nuvio's nav-bar settings for this frame.
        final navStyle = navSettings.navBarStyle;
        // Content must clear the pill top (see
        // [CustomBottomNavBar.contentClearance]); the real safe-area
        // padding is already in mq.padding.bottom, so only the remainder
        // is added. On Settings the pill is parked off-screen, so the
        // content keeps just the real safe area (pre-87 behaviour) and
        // the Settings screens take their small-value path.
        final navBarTotalHeight = onSettings
            ? 0.0
            : math.max(
                CustomBottomNavBar.contentClearance - mq.padding.bottom,
                0.0,
              );

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) {
            if (isAtDefaultHome) {
              // Same rule as the television branch: at the default home the
              // back button leaves the app instead of doing nothing.
              SystemNavigator.pop();
            } else {
              widget.navigationShell.goBranch(defaultIndex);
            }
          },
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            // No bottomNavigationBar: the bar is a Positioned overlay in
            // the body Stack (the package requires a Stack ancestor, and
            // it reads the real safe-area padding itself — so the bar sits
            // OUTSIDE the inflated MediaQuery below, while the content
            // sits inside it).
            body: Stack(
              children: [
                // The scroll listener for the ADAPTIVE collapse and
                // the b128 shrink morph (see [_onScrollNotification]).
                // NotificationListener is not a RenderObjectWidget, so
                // it adds nothing between the Stack and the nav's
                // Positioned chain.
                NotificationListener<ScrollNotification>(
                  onNotification: _onScrollNotification,
                  child: MediaQuery(
                    data: mq.copyWith(
                      padding: mq.padding.copyWith(
                        bottom: mq.padding.bottom + navBarTotalHeight,
                      ),
                      viewPadding: mq.viewPadding.copyWith(
                        bottom: mq.viewPadding.bottom + navBarTotalHeight,
                      ),
                    ),
                    child: _branchTransition(),
                  ),
                ),
                // b128 scroll-shrink (user 2026-12-05: "scroll down
                // karte navigation chota, upar pe AniBee ka tarha
                // banado"): in the ADAPTIVE style the pill morphs
                // 63 pt / insets 19 / labels into 52 pt / insets 60 /
                // icons-only over [kMotionPill], the moment downward
                // scrolling starts, and back the moment it scrolls up
                // or returns to the top (see [_onScrollNotification] /
                // [navShrunkForScroll]). It composes with Nuvio's
                // label collapse instead of stacking on it: the
                // package takes the smaller of the two heights and
                // the label narrowing yields to the shrink margin, so
                // the pill never double-shrinks (see
                // LiquidGlassNavBar.effectivePillHeight /
                // horizontalMarginFor in the package). EXPANDED /
                // COMPACT keep their pinned
                // geometry — the morph only runs in ADAPTIVE.
                // The park glide below sinks the pill below the
                // screen on Settings and rises it back on the return,
                // in every morph state (b131). Nested
                // TweenAnimationBuilders and the MediaQuery are all
                // non-render objects, so the package's root Positioned
                // still talks directly to this Stack — NEVER wrap the
                // pill in Transform/Padding/Align (the +15..+19
                // freeze rule).
                // Nuvio's label animation: the scroll state only holds
                // the 0/1 target; this tween glides the fraction over
                // 250 ms so the labels fade and the pill narrows in one
                // motion. A ValueListenableBuilder (not a render
                // object), so the package's root Positioned still talks
                // directly to this Stack (the +15..+19 freeze rule).
                ValueListenableBuilder<double>(
                  valueListenable: _navBarScrollState.targetFraction,
                  builder: (context, scrollTarget, _) {
                    // The target fraction for the style: ADAPTIVE
                    // follows the scroll state (and the b128 shrink,
                    // which fires the moment downward scrolling
                    // starts, before the 60 px label threshold),
                    // EXPANDED pins the labels on, COMPACT pins them
                    // off.
                    final targetFraction = navStyle == NavBarStyle.expanded
                        ? 1.0
                        : navStyle == NavBarStyle.compact
                            ? 0.0
                            : (_navShrunk ? 0.0 : scrollTarget);
                    return TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: targetFraction),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 250),
                      curve: Curves.easeOut,
                      builder: (context, labelFraction, _) {
                        // The shrink morph (insets + height), ADAPTIVE
                        // only. The bar is built inside the innermost
                        // builder (not passed as `child`) so it
                        // receives the animated values every frame —
                        // the package bar is a StatefulWidget, its
                        // drag/bubble state survives the rebuilds.
                        return TweenAnimationBuilder<double>(
                          tween: Tween<double>(
                            end: navStyle == NavBarStyle.adaptive &&
                                    _navShrunk
                                ? 1.0
                                : 0.0,
                          ),
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : kMotionPill,
                          curve: kMotionPillCurve,
                          builder: (context, shrinkT, _) {
                            final insets =
                                CustomBottomNavBar.insetsForShrink(shrinkT);
                            final pillHeight =
                                CustomBottomNavBar.heightForShrink(shrinkT);
                            // The Settings park glide over kMotionPage.
                            // The padding is a pure function of the
                            // morph and the park (21 − insets while
                            // parked out), so the pill never drifts up
                            // or down mid-morph and its top stays below
                            // the screen while parked, shrunk or not
                            // (b131).
                            return TweenAnimationBuilder<double>(
                              tween: Tween<double>(
                                end: onSettings ? 1.0 : 0.0,
                              ),
                              duration:
                                  MediaQuery.disableAnimationsOf(context)
                                      ? Duration.zero
                                      : kMotionPage,
                              curve: kMotionPageCurve,
                              builder: (context, parkT, _) {
                                final navPadding = lerpDouble(
                                  CustomBottomNavBar
                                      .navPaddingBottomForInsets(insets),
                                  CustomBottomNavBar
                                      .hiddenNavPaddingBottomFor(
                                    insets: insets,
                                    pillHeight: pillHeight,
                                  ),
                                  parkT,
                                )!;
                                return MediaQuery(
                                  data: mq.copyWith(
                                    padding: mq.padding
                                        .copyWith(bottom: navPadding),
                                  ),
                                  child: CustomBottomNavBar(
                                    branchIndices: navBranches,
                                    currentIndex: pillIndex,
                                    onTap: (position) => _onItemTapped(
                                      navBranches[position.clamp(
                                        0,
                                        navBranches.length - 1,
                                      )],
                                      context,
                                    ),
                                    labelFraction: labelFraction,
                                    glowEnabled:
                                        navSettings.navBarGlowEnabled,
                                    glassEnabled:
                                        navSettings.navBarGlassEnabled,
                                    compactSize:
                                        navStyle == NavBarStyle.compact,
                                    inactiveColorOverride: navSettings
                                                .navBarIconColorArgb ==
                                            null
                                        ? null
                                        : Color(
                                            navSettings
                                                .navBarIconColorArgb!,
                                          ),
                                    shrunk:
                                        CustomBottomNavBar.shrunkAt(shrinkT),
                                    insets: insets,
                                    pillHeight: pillHeight,
                                  ),
                                );
                              },
                            );
                          },
                        );
                      },
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
      loading: () => const Scaffold(body: Center(child: AppLoadingIndicator())),
      error: (err, stack) => Scaffold(
        body: Center(
          child: Text(
            AppLocalizations.of(context)!.errorPrefix(err.toString()),
          ),
        ),
      ),
    );
  }
}

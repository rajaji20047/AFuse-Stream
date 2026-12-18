import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raja/features/player/domain/source_row_status.dart';
import 'package:raja/features/player/presentation/widgets/player_control_components.dart'
    show PlayerBackButtonSlot;
import 'package:raja/features/player/presentation/vlc/player_startup_view.dart';
import 'package:raja/l10n/generated/app_localizations.dart';

/// The one view the player shows from "getting links" until the first frame,
/// and again when every source has failed.
///
/// Rendered on its own here: it is pure data in, callbacks out, so what it
/// shows and how it answers can be pinned without standing a player up.
const String _backdrop = 'https://img.example/backdrop.jpg';
const String _logo = 'https://img.example/logo.png';

const Size _phone = Size(390, 844);

/// The same phone sideways: Fuse's loading screen is landscape-only
/// (portrait stays black), so upstream's portrait-phone tests are
/// adapted to this size rather than deleted.
const Size _phoneLandscape = Size(844, 390);

/// A small landscape phone: wide, so the loading screen shows, but the list
/// is under the 400 compact threshold, so its columns are icons.
const Size _narrowWide = Size(700, 360);
const Size _desktop = Size(1280, 800);
const Size _television = Size(960, 540);

List<StartupRow> _rows(
  int count, {
  SourceReachability reachability = SourceReachability.notChecked,
  SourcePlayState playState = SourcePlayState.untried,
}) => [
  for (var i = 0; i < count; i++)
    StartupRow(
      label: 'Source $i',
      reachability: reachability,
      playState: playState,
    ),
];

Future<AppLocalizations> _english() =>
    AppLocalizations.delegate.load(const Locale('en'));

void main() {
  late List<int> picks;
  late int retries;
  late int doubleClicks;

  setUp(() {
    picks = <int>[];
    retries = 0;
    doubleClicks = 0;
  });

  Widget view({
    List<StartupRow> rows = const <StartupRow>[],
    int? currentIndex,
    bool failed = false,
    bool isTv = false,
    String? backdropUrl,
    String? logoUrl,
    String? status = 'Checking links…',
    String? detail,
    String? sourceName,
  }) => PlayerStartupView(
    title: 'A Film',
    logoUrl: logoUrl,
    backdropUrl: backdropUrl,
    status: status,
    detail: detail,
    sourceName: sourceName,
    rows: rows,
    currentIndex: currentIndex,
    failed: failed,
    isTv: isTv,
    onPick: picks.add,
    onBack: () {},
    onRetry: () => retries++,
    onDoubleClick: () => doubleClicks++,
  );

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size size = _desktop,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: child),
      ),
    );
    // Never settle: the spinners are endless and the artwork never resolves
    // under test.
    await tester.pump();
  }

  Finder row(int index) => find.byKey(PlayerStartupView.rowKey(index));

  testWidgets('there is no Skip: the rows are how the viewer moves on', (
    tester,
  ) async {
    final l10n = await _english();
    await pump(tester, view(rows: _rows(3), currentIndex: 0));

    expect(find.text(l10n.playerSkipSource), findsNothing);
    expect(find.text(l10n.skip), findsNothing);
  });

  // The rows are plainly a list of links; a line saying so under it was noise.
  // b131 (user 2026-12-12): smaller words, so more sources are visible
  // at once. Adapted to Fuse: the loading screen is landscape-only and
  // the list box stays capped (clamp(94, 235)), so on a landscape phone
  // the first badged rows show at once and the fifth is a short scroll
  // away - all five on screen, none pushed off it.
  testWidgets('five badged sources fit the landscape phone list', (
    tester,
  ) async {
    await pump(
      tester,
      view(
        status: null,
        rows: [
          for (var i = 0; i < 5; i++)
            StartupRow(
              label: 'KatDrama FSLv2 $i',
              reachability: SourceReachability.reachable,
              quality: '1080p',
              server: 'FSLv2',
            ),
        ],
        currentIndex: 0,
      ),
      size: _phoneLandscape,
    );
    // The Fuse box cap holds, and the first rows are on screen at once.
    expect(
      tester.getSize(find.byType(ListView)).height,
      lessThanOrEqualTo(235),
    );
    for (var i = 0; i < 3; i++) {
      expect(row(i), findsOneWidget, reason: 'row $i');
      expect(
        tester.getRect(row(i)).bottom,
        lessThanOrEqualTo(_phoneLandscape.height),
        reason: 'row $i on screen',
      );
    }
    // The fifth badged row is a short scroll away, still on screen.
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(row(4), findsOneWidget, reason: 'row 4 after scrolling');
    expect(tester.getRect(row(4)).top, greaterThanOrEqualTo(0));
    expect(
      tester.getRect(row(4)).bottom,
      lessThanOrEqualTo(_phoneLandscape.height),
      reason: 'row 4 on screen',
    );
  });

  testWidgets('no hint under the list', (tester) async {
    await pump(tester, view(rows: _rows(3), currentIndex: 0));

    expect(find.text('Select a link to play it'), findsNothing);
  });

  testWidgets('a detail line sits under the status, on one line', (
    tester,
  ) async {
    await pump(
      tester,
      view(
        status: 'Preparing torrent…',
        detail: '12/80 peers · 1.4 MB/s · 24 MB loaded',
      ),
    );
    final status = tester.getTopLeft(find.text('Preparing torrent…'));
    final detail = find.text('12/80 peers · 1.4 MB/s · 24 MB loaded');
    expect(detail, findsOneWidget);
    expect(tester.getTopLeft(detail).dy, greaterThan(status.dy));
    expect(tester.widget<Text>(detail).maxLines, 1);
  });

  testWidgets('selecting a row plays that row', (tester) async {
    await pump(tester, view(rows: _rows(3), currentIndex: 0));

    await tester.tap(row(2));
    await tester.pump(kDoubleTapTimeout);

    expect(picks, <int>[2]);
  });

  // b132 (user 2026-12-17): long-press a source copies its stream link,
  // without picking/playing it; a normal tap still picks.
  testWidgets('long-pressing a row copies its stream link, tap still picks', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pump(
      tester,
      view(
        rows: const <StartupRow>[
          StartupRow(
            label: 'Source 0',
            reachability: SourceReachability.reachable,
            streamUrl: 'https://example.com/film.mkv',
          ),
          StartupRow(
            label: 'Source 1',
            reachability: SourceReachability.reachable,
          ),
        ],
        currentIndex: 0,
      ),
    );

    await tester.longPress(row(0));
    await tester.pump();
    expect(copied, 'https://example.com/film.mkv');
    expect(picks, isEmpty);
    expect(find.text('Stream link copied'), findsOneWidget);

    await tester.tap(row(1));
    await tester.pump(kDoubleTapTimeout);
    expect(picks, <int>[1]);
  });

  // b128: one status per row, right — a green check when the source is
  // verified, a spinner while it resolves or opens, a red cross when it
  // failed, nothing where nothing is known. The word is heard (the
  // icon's semantic label), not read: the old two text columns are gone
  // (user 2026-12-05, Maatribhumi reference).
  testWidgets('each row carries one status: a check when verified, a '
      'spinner while resolving', (tester) async {
    final l10n = await _english();
    await pump(
      tester,
      view(
        rows: const <StartupRow>[
          StartupRow(label: 'a', reachability: SourceReachability.reachable),
          StartupRow(
            label: 'b',
            reachability: SourceReachability.reachable,
            playState: SourcePlayState.failed,
          ),
          StartupRow(
            label: 'c',
            reachability: SourceReachability.unreachable,
            playState: SourcePlayState.opening,
          ),
          StartupRow(label: 'd', reachability: SourceReachability.checking),
          StartupRow(label: 'e', reachability: SourceReachability.notChecked),
        ],
        currentIndex: 2,
      ),
    );

    // Verified: the green check, and the word is heard.
    expect(
      find.descendant(of: row(0), matching: find.byIcon(Icons.check_rounded)),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(l10n.playerSourceReachable)),
      findsOneWidget,
    );
    // Failed: the red cross, not the check.
    expect(
      find.descendant(of: row(1), matching: find.byIcon(Icons.close_rounded)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row(1), matching: find.byIcon(Icons.check_rounded)),
      findsNothing,
    );
    expect(
      find.bySemanticsLabel(RegExp(l10n.playerSourceUnplayable)),
      findsOneWidget,
    );
    // Opening and checking: a spinner.
    for (final i in <int>[2, 3]) {
      expect(
        find.descendant(
          of: row(i),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
        reason: 'row $i resolves',
      );
    }
    expect(
      find.bySemanticsLabel(RegExp(l10n.playerSourceOpening)),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(l10n.playerSourceChecking)),
      findsOneWidget,
    );
    // Not checked: no status at all — only the outline radio.
    expect(
      find.descendant(of: row(4), matching: find.byIcon(Icons.check_rounded)),
      findsNothing,
    );
    expect(
      find.descendant(of: row(4), matching: find.byIcon(Icons.close_rounded)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: row(4),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: row(4),
        matching: find.byIcon(Icons.radio_button_unchecked_rounded),
      ),
      findsOneWidget,
    );
    // And no status WORDS are read anywhere: they live in semantics.
    for (final label in <String>[
      l10n.playerSourceReachable,
      l10n.playerSourceUnplayable,
      l10n.playerSourceOpening,
      l10n.playerSourceChecking,
    ]) {
      expect(find.text(label), findsNothing, reason: label);
    }
  });

  // On this screen a blank already reads as "not asked yet", and every row
  // past the top three saying so is noise. The Sources panel still says it.
  testWidgets('a source nobody has checked leaves the column blank', (
    tester,
  ) async {
    final l10n = await _english();
    await pump(tester, view(rows: _rows(2)));

    expect(find.text(l10n.playerSourceNotChecked), findsNothing);
    expect(
      find.descendant(of: row(0), matching: find.byIcon(Icons.remove_rounded)),
      findsNothing,
    );
  });

  testWidgets('and blank on a narrow list too', (tester) async {
    await pump(tester, view(rows: _rows(2)), size: _narrowWide);

    expect(
      find.descendant(of: row(0), matching: find.byIcon(Icons.remove_rounded)),
      findsNothing,
    );
  });

  // b128: the row being opened shows it is resolving (the spinner);
  // the verified rows show the green check. One status per row, by
  // design — the old two-column layout that kept both words is gone
  // (user 2026-12-05, Maatribhumi reference).
  testWidgets('the row being opened shows it is resolving, the verified '
      'rows show the check', (tester) async {
    await pump(
      tester,
      view(
        rows: [
          const StartupRow(
            label: 'first',
            reachability: SourceReachability.reachable,
            playState: SourcePlayState.opening,
          ),
          ..._rows(2, reachability: SourceReachability.reachable),
        ],
        currentIndex: 0,
      ),
    );

    expect(
      find.descendant(
        of: row(0),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row(0), matching: find.byIcon(Icons.check_rounded)),
      findsNothing,
    );
    for (final i in <int>[1, 2]) {
      expect(
        find.descendant(of: row(i), matching: find.byIcon(Icons.check_rounded)),
        findsOneWidget,
        reason: 'row $i is verified',
      );
    }
  });

  testWidgets('a row nobody has opened shows its check result, not a '
      'play state', (tester) async {
    await pump(
      tester,
      view(rows: _rows(2, reachability: SourceReachability.reachable)),
    );

    expect(
      find.descendant(of: row(1), matching: find.byIcon(Icons.check_rounded)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row(1), matching: find.byIcon(Icons.close_rounded)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: row(1),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
  });

  // The row is its name, then the one status at its end. A radio stands
  // in front of the name (b130): filled green on the row being opened,
  // an outline on the rest.
  testWidgets('the radio stands in front of the name, the status '
      'behind it', (tester) async {
    await pump(
      tester,
      view(
        rows: const <StartupRow>[
          StartupRow(
            label: 'Hubstream',
            reachability: SourceReachability.reachable,
            playState: SourcePlayState.failed,
          ),
          StartupRow(
            label: 'Other',
            reachability: SourceReachability.reachable,
          ),
        ],
        currentIndex: 0,
      ),
    );

    expect(
      find.descendant(
        of: row(0),
        matching: find.byIcon(Icons.radio_button_checked_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: row(1),
        matching: find.byIcon(Icons.radio_button_unchecked_rounded),
      ),
      findsOneWidget,
    );
    // The name starts after the radio, not at the row's edge.
    final rowLeft = tester.getTopLeft(row(0)).dx;
    final nameLeft = tester.getTopLeft(find.text('Hubstream')).dx;
    expect(nameLeft - rowLeft, greaterThan(20));
    // Every status icon sits to the right of the name: the failed
    // row's cross, the verified row's check.
    for (final icon in <IconData>[Icons.close_rounded, Icons.check_rounded]) {
      final at = tester.getTopLeft(find.byIcon(icon));
      expect(at.dx, greaterThan(nameLeft));
    }
  });

  testWidgets('on a narrow list the status follows the name', (tester) async {
    await pump(
      tester,
      view(
        rows: const <StartupRow>[
          StartupRow(
            label: 'Hubstream',
            reachability: SourceReachability.reachable,
            playState: SourcePlayState.failed,
          ),
        ],
      ),
      size: _narrowWide,
    );

    final name = tester.getTopLeft(find.text('Hubstream')).dx;
    final played = tester.getTopLeft(find.byIcon(Icons.close_rounded)).dx;
    expect(name, lessThan(played));
  });

  // b129: the row wraps at a readable size — the whole source text, one
  // status icon. No status words are read as text; the word lives in the
  // icon's semantics, so a screen reader still hears it.
  testWidgets('the row wraps: full text, one status, and the word '
      'is heard, not read', (tester) async {
    final l10n = await _english();
    await pump(
      tester,
      view(
        rows: const <StartupRow>[
          StartupRow(
            label: 'first',
            reachability: SourceReachability.reachable,
            playState: SourcePlayState.failed,
          ),
        ],
      ),
      size: _narrowWide,
    );

    expect(find.text(l10n.playerSourceReachable), findsNothing);
    expect(find.text(l10n.playerSourceUnplayable), findsNothing);
    expect(
      find.descendant(of: row(0), matching: find.byIcon(Icons.close_rounded)),
      findsOneWidget,
    );
    // Exactly one status icon per row, beside the radio.
    expect(
      find.descendant(
        of: row(0),
        matching: find.byIcon(Icons.radio_button_unchecked_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row(0), matching: find.byIcon(Icons.check_rounded)),
      findsNothing,
    );
    // The row is one button, so its words merge into one label; the
    // failed word has to be in it.
    expect(
      find.bySemanticsLabel(RegExp(l10n.playerSourceUnplayable)),
      findsOneWidget,
      reason: 'a screen reader still hears the word',
    );
  });

  // b130: the facts wear pills under the name — quality, server, size,
  // in that order — instead of being folded into the text (b128) or the
  // text wrapping plain (b129). The name stays the plugin's label, in
  // full at a fixed readable size, never shrunk to ~9px (b128) and never
  // cut with '...' (standing rule).
  group('the pills under the name', () {
    test('quality, server and size become pills, in that order', () {
      expect(
        startupRowBadges(
          const StartupRow(
            label: 'Movies4u · Title',
            reachability: SourceReachability.notChecked,
            server: 'FSLv2',
            quality: '1080p',
            size: '8.43 GB',
          ),
        ),
        <String>['1080p', 'FSLv2', '8.43 GB'],
      );
      // No facts at all: no pills.
      expect(
        startupRowBadges(
          const StartupRow(
            label: 'Plain label',
            reachability: SourceReachability.notChecked,
          ),
        ),
        isEmpty,
      );
      // A fact on its own still becomes its pill.
      expect(
        startupRowBadges(
          const StartupRow(
            label: 'Plain label',
            reachability: SourceReachability.notChecked,
            size: '8.43 GB',
          ),
        ),
        <String>['8.43 GB'],
      );
    });

    testWidgets('a long label shows in full at a readable size, wrapping, '
        'never cut, pills under it', (tester) async {
      const label =
          'Movies4u · A Very Long Movie Title That Keeps Going And Going '
          '1080p WEB-DL H264 AAC 5.1 [FSLv2 Server]';
      await pump(
        tester,
        view(
          rows: const <StartupRow>[
            StartupRow(
              label: label,
              reachability: SourceReachability.reachable,
              server: 'FSLv2',
              quality: '1080p',
              size: '8.43 GB',
            ),
          ],
        ),
        // Adapted to Fuse: landscape phone (portrait shows no screen).
        size: _phoneLandscape,
      );

      // The whole label is on screen, not an ellipsis.
      expect(find.text(label), findsOneWidget);
      expect(
        find.descendant(of: row(0), matching: find.textContaining('…')),
        findsNothing,
      );
      final text = tester.widget<Text>(find.text(label));
      expect(text.overflow, isNot(TextOverflow.ellipsis));
      expect(text.maxLines, isNull, reason: 'no line cap: it wraps');
      // Fixed readable size — b128 shrank this to ~9px.
      expect(text.style?.fontSize, 14);
      // It wraps: taller than one 15px line, and it fits inside the row.
      final rowRect = tester.getRect(row(0));
      final textRect = tester.getRect(find.text(label));
      expect(textRect.height, greaterThan(21));
      expect(textRect.left, greaterThanOrEqualTo(rowRect.left));
      expect(textRect.right, lessThanOrEqualTo(rowRect.right));
      // And the facts wear pills under the name, in order.
      expect(find.text('1080p'), findsOneWidget);
      expect(find.text('FSLv2'), findsOneWidget);
      expect(find.text('8.43 GB'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('1080p')).dy,
        greaterThan(textRect.top),
        reason: 'the pills sit under the name',
      );
    });

    testWidgets('a row with no facts wears no pills', (tester) async {
      await pump(tester, view(rows: _rows(1)));

      expect(find.byType(Wrap), findsNothing);
    });

    testWidgets('a short label stays on one line', (tester) async {
      // Pumped at desktop width: the test font's glyphs run far wider
      // than the phone's, so the full reference label needs two lines
      // at phone size under test (one line on a real phone). The point
      // here is the layout: a label that fits stays on one line.
      const label = 'HubCloud [FSLv2] - 1080 [1.9GB]';
      await pump(
        tester,
        view(
          rows: const <StartupRow>[
            StartupRow(
              label: label,
              reachability: SourceReachability.reachable,
            ),
          ],
        ),
      );

      expect(find.text(label), findsOneWidget);
      final text = tester.widget<Text>(find.text(label));
      expect(text.style?.fontSize, 14);
      // One 15px line, plus the row's vertical padding.
      expect(tester.getSize(find.text(label)).height, lessThanOrEqualTo(22));
      expect(tester.getSize(row(0)).height, lessThan(50));
    });

    testWidgets('the current row wears the green border and tint, the '
        'rest stay plain', (tester) async {
      await pump(tester, view(rows: _rows(3), currentIndex: 1));

      BoxDecoration rowBox(int index) =>
          tester
                  .widget<DecoratedBox>(
                    find.descendant(
                      of: row(index),
                      matching: find.byWidgetPredicate(
                        (w) =>
                            w is DecoratedBox &&
                            w.decoration is BoxDecoration &&
                            (w.decoration as BoxDecoration).border is Border,
                      ),
                    ),
                  )
                  .decoration
              as BoxDecoration;

      final selected = rowBox(1);
      expect((selected.border as Border).top.color, Colors.green.shade300);
      expect(selected.color, Colors.green.withValues(alpha: 0.10));
      for (final i in <int>[0, 2]) {
        final plain = rowBox(i);
        expect((plain.border as Border).top.color, Colors.transparent);
        expect(plain.color, Colors.transparent);
      }
    });
  });

  // b129: the source name under the title wraps at a readable size too —
  // b128 cut it to one line with '...'.
  testWidgets('a long source name under the title wraps in full, never '
      'cut', (tester) async {
    const name =
        'Movies4u · Movies4u HubCloud [FSLv2 (Cloudflare R2)] NF WEB-DL '
        'DDP5 X264 [8.43 GB] · 1080p';
    await pump(
      tester,
      view(rows: _rows(1), sourceName: name),
      // Adapted to Fuse: landscape phone (portrait shows no screen).
      size: _phoneLandscape,
    );

    expect(find.text(name), findsOneWidget);
    final text = tester.widget<Text>(find.text(name));
    expect(text.overflow, isNot(TextOverflow.ellipsis));
    expect(
      text.maxLines,
      4,
      reason:
          'wraps, capped so the column stays '
          'bounded — no outer scroll view (it would break double-tap)',
    );
    expect(text.style?.fontSize, 13);
    expect(tester.getSize(find.text(name)).height, greaterThan(21));
  });

  // With the list up its rows say what is happening, so the screen passes no
  // status - and an absent one must not leave an empty line in the column.
  testWidgets('no status, no status line', (tester) async {
    await pump(tester, view(rows: _rows(2), currentIndex: 0, status: null));

    expect(find.text('A Film'), findsOneWidget);
    expect(find.text(''), findsNothing);
  });

  testWidgets('while the plugin is still answering there is no list', (
    tester,
  ) async {
    await pump(tester, view(status: 'Getting links from Fake…'));

    expect(find.text('Getting links from Fake…'), findsOneWidget);
    expect(find.byType(ListView), findsNothing);
  });

  // One loading screen only, the landscape one (user 2026-11-27): in
  // portrait the screen stays black until the player is wide — no title,
  // no rows, no backdrop, no Back.
  testWidgets('in portrait there is no loading screen: no title, no rows', (
    tester,
  ) async {
    await pump(
      tester,
      view(rows: _rows(2), backdropUrl: _backdrop),
      size: _phone,
    );

    expect(find.text('A Film'), findsNothing);
    expect(row(0), findsNothing);
    expect(find.byType(ListView), findsNothing);
    expect(find.byType(CachedNetworkImage), findsNothing);
    expect(find.byType(PlayerBackButtonSlot), findsNothing);
  });

  group('the backdrop', () {
    Finder backdrop() => find.byWidgetPredicate(
      (w) => w is CachedNetworkImage && w.imageUrl == _backdrop,
    );

    testWidgets('is behind the view on a desktop', (tester) async {
      await pump(tester, view(backdropUrl: _backdrop));
      expect(backdrop(), findsOneWidget);
    });

    testWidgets('is behind the view on a television', (tester) async {
      await pump(
        tester,
        view(backdropUrl: _backdrop, isTv: true),
        size: _television,
      );
      expect(backdrop(), findsOneWidget);
    });

    testWidgets('is left off a phone', (tester) async {
      await pump(tester, view(backdropUrl: _backdrop), size: _phone);
      expect(backdrop(), findsNothing);
    });
  });

  testWidgets("the title's own logo is shown when it has one", (tester) async {
    await pump(tester, view(logoUrl: _logo));
    expect(
      find.byWidgetPredicate(
        (w) => w is CachedNetworkImage && w.imageUrl == _logo,
      ),
      findsOneWidget,
    );
  });

  testWidgets('every source failed: an error, not a spinner, and Retry', (
    tester,
  ) async {
    final l10n = await _english();
    await pump(
      tester,
      view(
        rows: _rows(3, playState: SourcePlayState.failed),
        failed: true,
        status: 'None of the 3 sources would play.',
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);

    await tester.tap(find.text(l10n.retry));
    await tester.pump(kDoubleTapTimeout);
    expect(retries, 1);
  });

  testWidgets('a double-click on the status line asks for full screen', (
    tester,
  ) async {
    await pump(tester, view(rows: _rows(3), currentIndex: 0));
    final at = tester.getCenter(find.text('Checking links…'));

    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at);
    await tester.pump(kDoubleTapTimeout);

    expect(doubleClicks, 1);
    expect(picks, isEmpty);
  });

  group('the list', () {
    double rowTopInList(WidgetTester tester, int index) =>
        tester.getTopLeft(row(index)).dy -
        tester.getTopLeft(find.byType(ListView)).dy;

    double scrollOffset(WidgetTester tester) => tester
        .state<ScrollableState>(find.byType(Scrollable).last)
        .position
        .pixels;

    // b129: rows are variable height now (long names wrap), so the follow
    // is measured, not arithmetic — the current row lands near the top,
    // about one row below it, with the row before it still in view.
    testWidgets('follows the current row, near the top', (tester) async {
      final rows = _rows(20);
      await pump(tester, view(rows: rows, currentIndex: 0));
      expect(scrollOffset(tester), 0);

      await pump(tester, view(rows: rows, currentIndex: 10));
      await tester.pump(const Duration(milliseconds: 400));

      final top = rowTopInList(tester, 10);
      expect(top, greaterThan(0));
      // Near the top: ensureVisible alignment 0.2 of the (b131 taller)
      // list, so the previous row stays in view above it.
      expect(top, lessThan(tester.getSize(find.byType(ListView)).height * 0.3));
      expect(rowTopInList(tester, 9), lessThan(top));
    });

    // The old overlay re-scrolled on every rebuild, so a status landing on any
    // row yanked the list back from wherever the viewer had scrolled it.
    testWidgets('stays where the viewer scrolled it until the current row '
        'changes', (tester) async {
      final rows = _rows(20);
      await pump(tester, view(rows: rows, currentIndex: 10));
      await tester.pump(const Duration(milliseconds: 400));

      await tester.drag(find.byType(ListView), const Offset(0, 2000));
      await tester.pump(const Duration(milliseconds: 400));
      expect(scrollOffset(tester), 0);

      final changed = [...rows]
        ..[3] = const StartupRow(
          label: 'Source 3',
          reachability: SourceReachability.unreachable,
        );
      await pump(tester, view(rows: changed, currentIndex: 10));
      await tester.pump(const Duration(milliseconds: 400));

      expect(scrollOffset(tester), 0);
    });
  });

  group('on a television', () {
    bool focusIsIn(Finder finder) {
      final focused = FocusManager.instance.primaryFocus?.context;
      if (focused == null) return false;
      final target = finder.evaluate().single;
      var found = false;
      focused.visitAncestorElements((element) {
        if (element == target) found = true;
        return !found;
      });
      return found || focused == target;
    }

    testWidgets('the remote lands on the current row', (tester) async {
      await pump(
        tester,
        view(rows: _rows(5), currentIndex: 3, isTv: true),
        size: _television,
      );
      await tester.pump();

      expect(focusIsIn(row(3)), isTrue);
    });

    testWidgets('and on the first row while nothing is being opened', (
      tester,
    ) async {
      await pump(tester, view(rows: _rows(5), isTv: true), size: _television);
      await tester.pump();

      expect(focusIsIn(row(0)), isTrue);
    });

    testWidgets('Retry takes the remote once every source has failed', (
      tester,
    ) async {
      final l10n = await _english();
      await pump(
        tester,
        view(rows: _rows(3), currentIndex: 0, isTv: true),
        size: _television,
      );
      await tester.pump();

      await pump(
        tester,
        view(
          rows: _rows(3, playState: SourcePlayState.failed),
          failed: true,
          isTv: true,
        ),
        size: _television,
      );
      await tester.pump();

      expect(
        focusIsIn(
          find.ancestor(
            of: find.text(l10n.retry),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        ),
        isTrue,
      );
    });
  });
}

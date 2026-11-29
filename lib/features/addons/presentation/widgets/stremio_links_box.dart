/// A box listing a title's Stremio links directly on its details page.
///
/// Shown only when a Stremio stream add-on is installed (the details page
/// shows the merged "Sources" card instead when there is none). The links
/// are asked for in the background while the page is open, ranked the way
/// the sources sheet ranks them.
///
/// The box stays collapsed to one header row — title, link count, and a
/// chevron — until the header is tapped. Expanding it lists every link,
/// and a tap on a row plays straight away.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/addons/data/addon_repository.dart';
import '../../../../core/addons/data/addon_stream_service.dart';
import '../../../../core/addons/models/addon_stream_source.dart';
import '../../../../core/domain/entity/multimedia_item.dart';
import '../../../details/presentation/widgets/source_section_card.dart';
import '../addon_direct_play.dart';

/// The links fetch's key: the request by value, so a page that rebuilds
/// with an equal request asks nothing again.
typedef StremioLinksKey = ({
  String type,
  String contentId,
  String? videoId,
  int? season,
  int? episode,
  String? imdbId,
  int? tmdbId,
  String? title,
  int? year,
});

StremioLinksKey stremioLinksKey(AddonStreamRequest request) => (
      type: request.type,
      contentId: request.contentId,
      videoId: request.videoId,
      season: request.season,
      episode: request.episode,
      imdbId: request.imdbId,
      tmdbId: request.tmdbId,
      title: request.title,
      year: request.year,
    );

/// The title's playable Stremio links, best first. Empty when no stream
/// add-on is installed or none of them answered with a playable link.
final stremioLinksProvider = FutureProvider.autoDispose
    .family<List<AddonStreamSource>, StremioLinksKey>((ref, key) async {
  final addons = AddonStreamService.streamProvidersOf(
    ref.read(addonRepositoryProvider).enabled,
  );
  if (addons.isEmpty) return const [];
  final service = ref.read(addonStreamServiceProvider);
  final request = AddonStreamRequest(
    type: key.type,
    contentId: key.contentId,
    videoId: key.videoId,
    season: key.season,
    episode: key.episode,
    imdbId: key.imdbId,
    tmdbId: key.tmdbId,
    title: key.title,
    year: key.year,
  );
  var last = const AddonStreamProgress();
  await for (final progress in service.resolve(
    addons: addons,
    request: request,
  )) {
    last = progress;
  }
  final playable = [
    for (final stream in last.streams)
      if (stream.isPlayable) stream,
  ];
  return rankAddonStreams(playable, title: key.title, year: key.year);
});

class StremioLinksBox extends ConsumerStatefulWidget {
  const StremioLinksBox({
    super.key,
    required this.item,
    required this.request,
    this.episode,
    this.compact = false,
  });

  /// The title the links are for (a TMDB title here).
  final MultimediaItem item;

  /// The stream request the links were asked with.
  final AddonStreamRequest request;

  /// The episode the links are for, or null for a movie.
  final Episode? episode;

  final bool compact;

  @override
  ConsumerState<StremioLinksBox> createState() => _StremioLinksBoxState();
}

class _StremioLinksBoxState extends ConsumerState<StremioLinksBox> {
  /// Collapsed by default: one header row. The header tap expands the box
  /// to list every link, and the user picks one from there.
  bool _expanded = false;

  /// A tap is already launching the player: ignore further taps until it
  /// returns, so a double-tap cannot launch two players at once.
  bool _playing = false;

  Future<void> _play(
    BuildContext context,
    WidgetRef ref,
    List<AddonStreamSource> links,
    AddonStreamSource selected,
  ) async {
    if (_playing) return;
    _playing = true;
    try {
      await playAddonLinks(
        context,
        ref,
        item: widget.item,
        request: widget.request,
        links: links,
        selected: selected,
        episode: widget.episode,
      );
    } finally {
      _playing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final linksAsync = ref.watch(
      stremioLinksProvider(stremioLinksKey(widget.request)),
    );
    final theme = Theme.of(context);
    final links = linksAsync.asData?.value;
    final hasLinks = links != null && links.isNotEmpty;
    return SourceSectionCard(
      icon: Icons.play_circle_outline_rounded,
      title: 'Stremio links',
      compact: widget.compact,
      badge: hasLinks ? SourceSectionBadge(label: '${links.length}') : null,
      trailing: hasLinks
          ? Icon(
              _expanded
                  ? Icons.expand_less_rounded
                  : Icons.expand_more_rounded,
              color: theme.colorScheme.primary,
            )
          : null,
      onHeaderTap: hasLinks
          ? () => setState(() => _expanded = !_expanded)
          : null,
      child: linksAsync.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (_, _) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'Could not fetch Stremio links.',
            style: theme.textTheme.bodyMedium,
          ),
        ),
        data: (links) {
          if (links.isEmpty) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No Stremio links found for this title.',
                style: theme.textTheme.bodyMedium,
              ),
            );
          }
          if (!_expanded) return const SizedBox.shrink();
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final link in links)
                _LinkRow(
                  link: link,
                  onTap: () => _play(context, ref, links, link),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.link, required this.onTap});

  final AddonStreamSource link;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = link.sizeLabel;
    final subtitle = [
      link.addonName,
      link.qualityLabel,
      if (size != null) size,
    ].join(' · ');
    return ListTile(
      // The card's content bleeds to its edge while the header is inset by
      // the card gutter, so the rows take the same gutter or the text sits
      // flush against the card's border.
      contentPadding: const EdgeInsets.symmetric(
        horizontal: SourceSectionCard.gutter,
      ),
      leading: Icon(
        link.isTorrent
            ? Icons.download_rounded
            : Icons.play_circle_outline_rounded,
        color: theme.colorScheme.primary,
      ),
      title: Text(
        link.subtitleLine,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: onTap,
    );
  }
}

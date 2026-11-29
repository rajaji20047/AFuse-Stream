/// Playing a Stremio title from its add-ons' links (Stremio direct play):
/// what its Play button, its episodes and the sources sheet's rows share, and
/// which episode a show's Play button plays.
library;

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/addons/data/addon_own_links.dart';
import '../../../core/addons/data/addon_playback_launcher.dart';
import '../../../core/addons/data/addon_repository.dart';
import '../../../core/addons/data/addon_stream_service.dart';
import '../../../core/addons/models/addon_meta.dart';
import '../../../core/addons/models/addon_stream_source.dart';
import '../../../core/domain/entity/multimedia_item.dart';
import '../../../core/storage/episode_watch_repository.dart';
import '../../../core/storage/history_repository.dart';
import '../../../core/storage/settings_repository.dart';
import '../../sources/domain/last_used_source.dart';
import '../../details/presentation/playback_launcher.dart';
import '../../settings/presentation/player_settings_provider.dart';

/// Plays [links] - playable ones, best first - for [item]: [selected], or the
/// first, with the rest as the player's other sources.
///
/// A torrent goes through the debrid service first when one is set up, as the
/// sources sheet always did; [onStatus] hears how that goes, and null when it
/// is over. The item handed to the player names the install whose link plays
/// ([MultimediaItem.streamAddonUrl]) and the type it was asked by, so the
/// player asks that add-on for the next episode too; the add-on that described
/// the title stays named as it was. [beforeLaunch] runs just before the player
/// opens: the sheet closes itself there.
///
/// Completes when the player has closed again; false when there was nothing
/// to play.
Future<bool> playAddonLinks(
  BuildContext context,
  WidgetRef ref, {
  required MultimediaItem item,
  required AddonStreamRequest request,
  required List<AddonStreamSource> links,
  AddonStreamSource? selected,
  Episode? episode,
  void Function(String? status)? onStatus,
  VoidCallback? beforeLaunch,
}) async {
  final first = selected ?? links.firstOrNull;
  if (first == null) return false;
  final chosen = await viaDebrid(ref.read, first, onStatus: onStatus);
  // The page may have been popped during the debrid wait: reading
  // through a disposed widget's ref throws (Riverpod 3), so bail
  // before the first ref.read below.
  if (!context.mounted) return false;

  final converter = ref.read(addonStreamConverterProvider);
  final streams = converter.toStreamResults(links, selected: chosen);
  if (streams.isEmpty) return false;

  // Which player opens this is a setting, so it is the launcher's call, not
  // the caller's. Resolved here rather than inside the launcher because the
  // sheet is about to pop and a cold settings box would otherwise finish
  // loading after its context is gone.
  final launcher = ref.read(playbackLauncherProvider);
  await ref.read(playerSettingsProvider.future);
  if (!context.mounted) return false;

  // The install whose link plays: the one that described the title when that
  // is the add-on (of two installs of one add-on, the one that listed it).
  final installs = ref.read(addonRepositoryProvider).enabled;
  final named = installs.firstWhereOrNull(
    (a) => a.manifestUrl == item.addonUrl,
  );
  final source = named != null && named.id == chosen.addonId
      ? named
      : installs.firstWhereOrNull((a) => a.id == chosen.addonId);

  // The source this title plays on is remembered here, for every play
  // — a row picked in the sources sheet (an add-on's, a plugin's or a
  // Nuvio provider's alike) and a direct play — so "Last used" and a
  // later resume continue on it.
  //
  // Build 75: it has to be here, before the player opens. The sheet
  // used to record its own picks after this call returned, which is
  // when the player has closed again; the sheet is long gone by then,
  // and reading the settings through a disposed widget's `ref` throws
  // (flutter_riverpod 3: "Using ref when a widget is about to or has
  // been unmounted is unsafe"). The error was swallowed, so no pick
  // from the sheet was ever remembered: no "Last used", and build 74's
  // resume had nothing to play.
  try {
    unawaited(
      rememberLastUsedSource(
        ref.read(settingsRepositoryProvider),
        item.url,
        addonSourceKey(first),
      ),
    );
  } catch (_) {}

  beforeLaunch?.call();
  await launcher.playResolved(
    context,
    item: item.copyWith(
      streamAddonUrl: source?.manifestUrl,
      addonType: request.type,
    ),
    videoUrl: converter.videoUrlFor(
      contentId: request.contentId,
      videoId: request.videoId,
    ),
    episode: converter.episodeFor(episode, request.videoId),
    streams: streams,
  );
  return true;
}

/// The episode a show's Play button plays, by the regular details page's rule
/// (`DetailsController`) on the add-on's numbered episodes: the episode last
/// watched while unfinished, the next one once it is finished, else the first
/// not yet watched, else the last. Null for a movie, and for a show whose
/// add-on numbers no episodes.
AddonVideo? addonPlayTarget(
  AddonMeta meta, {
  required HistoryRepository history,
  required EpisodeWatchRepository watched,
  HistoryItem? lastWatched,
}) {
  if (!meta.isShow) return null;
  final episodes = [
    for (final video in meta.videos)
      if ((video.season ?? 0) > 0 && (video.episode ?? 0) > 0) video,
  ];
  if (episodes.isEmpty) return null;
  bool done(AddonVideo video) => watched.isWatched(meta.id, video.toEpisode());

  final last = history.getLastEpisodeUrl(meta.id);
  if (last != null) {
    var index = episodes.indexWhere((v) => v.id == last);
    if (index == -1 &&
        lastWatched?.season != null &&
        lastWatched?.episode != null) {
      index = episodes.indexWhere(
        (v) =>
            v.season == lastWatched!.season && v.episode == lastWatched.episode,
      );
    }
    if (index != -1) {
      final matched = episodes[index];
      if (!done(matched)) return matched;
      return index + 1 < episodes.length ? episodes[index + 1] : matched;
    }
  }
  return episodes.firstWhereOrNull((v) => !done(v)) ?? episodes.last;
}

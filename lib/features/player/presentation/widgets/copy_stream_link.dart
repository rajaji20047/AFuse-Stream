import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/widgets/app_snack_bar.dart';

/// Copies a source's stream link (b132, user 2026-12-17: long-press a
/// source to copy its link). Only the URL — never headers or the name —
/// so what lands on the clipboard pastes straight into another player.
/// Light haptic + an English snackbar; playback/selection untouched
/// (the long-press recogniser wins the gesture arena over tap).
void copyStreamLink(BuildContext context, String url) {
  if (url.isEmpty) return;
  unawaited(Clipboard.setData(ClipboardData(text: url)));
  unawaited(HapticFeedback.lightImpact());
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    appSnackBar(
      content: const Text('Stream link copied'),
      duration: const Duration(seconds: 2),
    ),
  );
}

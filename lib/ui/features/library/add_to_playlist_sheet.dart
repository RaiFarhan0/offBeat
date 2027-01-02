import 'package:flutter/material.dart';

import '../../../domain/models/track.dart';
import '../../core/motion_widgets.dart';
import '../../core/offbeat_theme.dart';
import '../../view_models/library_viewmodel.dart';

/// Opens a clean modal sheet to add or remove [track] across any user playlist (or create a new one).
Future<void> showAddToPlaylistSheet(
  BuildContext context, {
  required LibraryViewModel library,
  required Track track,
}) {
  final p = context.palette;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: p.canvas,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return AnimatedBuilder(
        animation: library,
        builder: (_, _) {
          final playlists = library.playlists;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Add to Playlist',
                              style: TextStyle(
                                color: p.ink,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${track.title} • ${track.artist}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: p.mutedInk, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonal(
                        onPressed: () => _openQuickCreatePlaylist(
                          ctx,
                          library: library,
                          track: track,
                        ),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('+ New', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (playlists.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'No playlists yet. Tap "+ New" to create one.',
                        style: TextStyle(color: p.mutedInk, fontSize: 12.5),
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 340),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: playlists.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final pl = playlists[idx];
                          final contains =
                              pl.tracks.any((t) => t.id == track.id);
                          return OffbeatTapScale(
                            onTap: () async {
                              if (contains) {
                                await library.removeTrackFromPlaylist(
                                  pl.id,
                                  track.id,
                                );
                              } else {
                                await library.addTrackToPlaylist(pl.id, track);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: contains ? p.secondary : p.card,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: contains ? p.accent : p.border,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    contains
                                        ? Icons.check_circle_rounded
                                        : Icons.add_circle_outline_rounded,
                                    size: 20,
                                    color: contains ? p.accent : p.mutedInk,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          pl.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: p.ink,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          '${pl.tracks.length} tracks',
                                          style: TextStyle(
                                            color: p.mutedInk,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

void _openQuickCreatePlaylist(
  BuildContext context, {
  required LibraryViewModel library,
  required Track track,
}) {
  final p = context.palette;
  final ctrl = TextEditingController();
  var saving = false;
  showDialog<void>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            backgroundColor: p.card,
            title: Text(
              'New Playlist',
              style: TextStyle(color: p.ink, fontWeight: FontWeight.w800),
            ),
            content: TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Late Night Vibes',
                border: OutlineInputBorder(),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final name = ctrl.text.trim();
                        if (name.isEmpty) return;
                        setDialogState(() => saving = true);
                        try {
                          final pl = await library.createCustomPlaylist(name);
                          await library.addTrackToPlaylist(pl.id, track);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        } finally {
                          if (ctx.mounted) setDialogState(() => saving = false);
                        }
                      },
                child: const Text('Create & Add'),
              ),
            ],
          );
        },
      );
    },
  ).whenComplete(ctrl.dispose);
}

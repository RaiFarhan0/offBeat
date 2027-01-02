import 'package:flutter/material.dart';

import '../../../data/services/share_card_helper.dart';
import '../../../domain/models/track.dart';
import '../../core/motion_widgets.dart';
import '../../core/offbeat_theme.dart';

/// Opens a visual Spotify-style Share Card sheet for a Track, Lyric quote, or Playlist.
Future<void> showShareCardSheet(
  BuildContext context, {
  required String title,
  required String subtitle,
  String? quote,
  String? artworkUrl,
  Track? track,
  String tagLabel = 'NOW PLAYING',
}) {
  final p = context.palette;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: p.canvas,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => _ShareCardSheetBody(
      title: title,
      subtitle: subtitle,
      quote: quote,
      artworkUrl: artworkUrl,
      track: track,
      tagLabel: tagLabel,
    ),
  );
}

class _ShareCardSheetBody extends StatefulWidget {
  const _ShareCardSheetBody({
    required this.title,
    required this.subtitle,
    this.quote,
    this.artworkUrl,
    this.track,
    required this.tagLabel,
  });

  final String title;
  final String subtitle;
  final String? quote;
  final String? artworkUrl;
  final Track? track;
  final String tagLabel;

  @override
  State<_ShareCardSheetBody> createState() => _ShareCardSheetBodyState();
}

class _ShareCardSheetBodyState extends State<_ShareCardSheetBody> {
  final GlobalKey _boundaryKey = GlobalKey();
  int _styleIndex = 0; // 0 = Dark, 1 = Accent, 2 = Light

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bgColor = switch (_styleIndex) {
      1 => p.accent,
      2 => const Color(0xFFF6F5F1),
      _ => const Color(0xFF141413),
    };
    final fgColor = _styleIndex == 2
        ? const Color(0xFF111111)
        : (_styleIndex == 1 ? p.onAccent : const Color(0xFFF6F5F1));
    final subColor = fgColor.withValues(alpha: 0.72);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text(
                  'Share Card',
                  style: TextStyle(
                    color: p.ink,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _StyleDot(
                      label: 'Dark',
                      selected: _styleIndex == 0,
                      onTap: () => setState(() => _styleIndex = 0),
                    ),
                    _StyleDot(
                      label: 'Accent',
                      selected: _styleIndex == 1,
                      onTap: () => setState(() => _styleIndex = 1),
                    ),
                    _StyleDot(
                      label: 'Light',
                      selected: _styleIndex == 2,
                      onTap: () => setState(() => _styleIndex = 2),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            RepaintBoundary(
              key: _boundaryKey,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.14),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            color: fgColor.withValues(alpha: 0.12),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: widget.artworkUrl != null &&
                                  widget.artworkUrl!.isNotEmpty
                              ? Image.network(
                                  widget.artworkUrl!,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Icon(
                                    Icons.music_note_rounded,
                                    color: fgColor,
                                  ),
                                )
                              : (widget.track != null
                                  ? OffbeatArtwork(
                                      track: widget.track!,
                                      size: 54,
                                      borderRadius: 14,
                                    )
                                  : Icon(
                                      Icons.music_note_rounded,
                                      color: fgColor,
                                    )),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: fgColor,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                widget.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: subColor,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (widget.quote != null && widget.quote!.trim().isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Text(
                        '"${widget.quote!.trim()}"',
                        style: TextStyle(
                          color: fgColor,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          height: 1.32,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          widget.tagLabel,
                          style: TextStyle(
                            color: subColor,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1,
                          ),
                        ),
                        Text(
                          'offBeat',
                          style: TextStyle(
                            color: fgColor,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: p.accent,
                  foregroundColor: p.onAccent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                onPressed: () {
                  final text = widget.quote != null && widget.quote!.isNotEmpty
                      ? '"${widget.quote!}" — ${widget.title} (${widget.subtitle}) via offBeat'
                      : '${widget.title} — ${widget.subtitle} on offBeat';
                  ShareCardHelper.shareWidgetCard(
                    context: context,
                    boundaryKey: _boundaryKey,
                    fallbackText: text,
                  );
                },
                icon: const Icon(Icons.ios_share_rounded, size: 18),
                label: const Text(
                  'Share Image Card',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StyleDot extends StatelessWidget {
  const _StyleDot({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}

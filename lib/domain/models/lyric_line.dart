/// Single timestamped lyric line parsed from LRC or plain lyrics.
class LyricLine {
  const LyricLine({
    required this.timestamp,
    required this.text,
  });

  final Duration timestamp;
  final String text;

  static final RegExp _lrcTagRegex =
      RegExp(r'\[(\d{1,3}):(\d{2})(?:\.(\d{1,3}))?\]');
  static final RegExp _wordTagRegex =
      RegExp(r'<\d{1,3}:\d{2}(?:\.\d{1,3})?>');

  /// Parses `.lrc` content into sorted [LyricLine] entries, supporting multi-timestamp lines.
  static List<LyricLine> parseLrc(String rawLrc) {
    final result = <LyricLine>[];
    for (final line in rawLrc.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final tags = <Duration>[];
      var offset = 0;
      while (offset < trimmed.length) {
        final match = _lrcTagRegex.matchAsPrefix(trimmed, offset);
        if (match == null) break;
        final min = int.tryParse(match.group(1) ?? '0') ?? 0;
        final sec = int.tryParse(match.group(2) ?? '0') ?? 0;
        if (sec < 60) {
          final msRaw = match.group(3) ?? '0';
          final ms = int.tryParse(msRaw.padRight(3, '0').substring(0, 3)) ?? 0;
          tags.add(Duration(minutes: min, seconds: sec, milliseconds: ms));
        }
        offset = match.end;
      }
      if (tags.isEmpty) continue;
      final text =
          trimmed.substring(offset).replaceAll(_wordTagRegex, '').trim();
      if (text.isEmpty) continue;
      for (final ts in tags) {
        result.add(LyricLine(timestamp: ts, text: text));
      }
    }
    result.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return result;
  }

  /// Converts plain un-synced lyrics into evenly spaced display lines.
  static List<LyricLine> fromPlainText(String plainText, int durationSeconds) {
    final lines = plainText
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return const [];
    final totalMs = (durationSeconds > 0 ? durationSeconds : 180) * 1000;
    return [
      for (var i = 0; i < lines.length; i++)
        LyricLine(
          timestamp: Duration(milliseconds: (i * totalMs) ~/ lines.length),
          text: lines[i],
        ),
    ];
  }
}

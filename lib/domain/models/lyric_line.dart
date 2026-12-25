/// Single timestamped lyric line parsed from LRC or plain lyrics.
class LyricLine {
  const LyricLine({
    required this.timestamp,
    required this.text,
  });

  final Duration timestamp;
  final String text;

  static final RegExp _lrcRegex = RegExp(r'^\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)$');

  /// Parses `.lrc` content into sorted [LyricLine] entries.
  static List<LyricLine> parseLrc(String rawLrc) {
    final result = <LyricLine>[];
    for (final line in rawLrc.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final match = _lrcRegex.firstMatch(trimmed);
      if (match == null) continue;
      final min = int.tryParse(match.group(1) ?? '0') ?? 0;
      final sec = int.tryParse(match.group(2) ?? '0') ?? 0;
      final msRaw = match.group(3) ?? '0';
      final ms = int.tryParse(msRaw.padRight(3, '0').substring(0, 3)) ?? 0;
      final text = (match.group(4) ?? '').trim();
      if (text.isEmpty) continue;
      result.add(
        LyricLine(
          timestamp: Duration(minutes: min, seconds: sec, milliseconds: ms),
          text: text,
        ),
      );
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
    final stepMs = totalMs ~/ lines.length;
    return [
      for (var i = 0; i < lines.length; i++)
        LyricLine(
          timestamp: Duration(milliseconds: i * stepMs),
          text: lines[i],
        ),
    ];
  }
}

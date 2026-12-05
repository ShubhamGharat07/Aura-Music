import 'package:aura_music/features/lyrics/domain/entities/lyrics.dart';

abstract final class LrcParser {
  static final RegExp _tag = RegExp(
    r'\[(?:(\d{1,3}):)?(\d{1,2}):(\d{1,2})(?:[.:](\d{1,3}))?\]',
  );
  static final RegExp _offset = RegExp(
    r'\[offset:\s*([+-]?\d+)\]',
    caseSensitive: false,
  );
  static final RegExp _metadata = RegExp(r'\[[a-zA-Z]+:[^\]]*\]');

  static Lyrics? build({String? synced, String? plain}) {
    final syncedLines = parseSynced(synced);
    if (syncedLines.isNotEmpty) {
      return Lyrics(lines: syncedLines, synced: true);
    }
    final plainLines = parseSynced(plain);
    if (plainLines.isNotEmpty) {
      return Lyrics(lines: plainLines, synced: true);
    }
    final plainTextLines = parsePlain(plain);
    if (plainTextLines.isNotEmpty) {
      return Lyrics(lines: plainTextLines, synced: false);
    }
    return null;
  }

  static List<LyricLine> parseSynced(String? source) {
    if (source == null || source.trim().isEmpty) return const [];
    final offsetMatch = _offset.firstMatch(source);
    final offset = offsetMatch == null
        ? 0
        : int.tryParse(offsetMatch.group(1) ?? '') ?? 0;

    final lines = <LyricLine>[];
    final seen = <(int, String)>{};
    for (final raw in source.split('\n')) {
      final matches = _tag.allMatches(raw).toList();
      if (matches.isEmpty) continue;
      final text = raw
          .replaceAll(_tag, '')
          .replaceAll(_metadata, '')
          .trim();
      if (text.isEmpty) continue;
      for (final match in matches) {
        final time = _toDuration(match, offset);
        final key = (time.inMilliseconds, text);
        if (!seen.add(key)) continue;
        lines.add(LyricLine(text: text, time: time));
      }
    }
    lines.sort(
      (a, b) => (a.time ?? Duration.zero).compareTo(b.time ?? Duration.zero),
    );
    return lines;
  }

  static List<LyricLine> parsePlain(String? source) {
    if (source == null || source.trim().isEmpty) return const [];
    return source
        .split('\n')
        .map((line) => line.replaceAll(_metadata, '').trim())
        .where((line) => line.isNotEmpty)
        .map((line) => LyricLine(text: line))
        .toList(growable: false);
  }

  static Duration _toDuration(RegExpMatch match, int offsetMs) {
    final hours = int.tryParse(match.group(1) ?? '') ?? 0;
    final minutes = int.tryParse(match.group(2) ?? '') ?? 0;
    final seconds = int.tryParse(match.group(3) ?? '') ?? 0;
    final fraction = match.group(4);
    var millis = 0;
    if (fraction != null) {
      millis = int.parse(fraction.padRight(3, '0'));
    }
    final total =
        Duration(hours: hours, minutes: minutes, seconds: seconds).inMilliseconds +
        millis +
        offsetMs;
    return Duration(milliseconds: total < 0 ? 0 : total);
  }
}

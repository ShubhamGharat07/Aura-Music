import 'package:aura_music/features/lyrics/data/datasources/lrclib_remote_data_source.dart';
import 'package:aura_music/features/player/domain/entities/track.dart';

final class LyricsQuery {
  const LyricsQuery({
    required this.rawTitle,
    required this.title,
    required this.primaryArtist,
    required this.artists,
    this.album,
    required this.durationSeconds,
  });

  factory LyricsQuery.fromTrack(Track track) {
    final rawTitle = track.title.trim();
    final title = _cleanTitle(rawTitle);
    final artists = _splitArtists(track.artist);
    final album = _cleanText(track.album ?? '');
    return LyricsQuery(
      rawTitle: rawTitle,
      title: title.isEmpty ? rawTitle : title,
      primaryArtist: artists.isEmpty ? '' : artists.first,
      artists: artists,
      album: album.isEmpty ? null : album,
      durationSeconds: track.duration.inSeconds,
    );
  }

  final String rawTitle;
  final String title;
  final String primaryArtist;
  final List<String> artists;
  final String? album;
  final int durationSeconds;

  String get searchQuery =>
      [title, if (primaryArtist.isNotEmpty) primaryArtist].join(' ').trim();

  String get titleKey => _normalize(title);

  List<String> get artistKeys =>
      artists.map(_normalize).where((value) => value.isNotEmpty).toList();

  String? get albumKey {
    final value = album;
    if (value == null) return null;
    final normalized = _normalize(value);
    return normalized.isEmpty ? null : normalized;
  }

  static final RegExp _brackets = RegExp(r'\s*[\(\[][^\)\]]*[\)\]]');
  static final RegExp _featuring = RegExp(
    r'\s+(?:feat\.?|ft\.?|featuring)\s+.*$',
    caseSensitive: false,
  );
  static final RegExp _versionSuffix = RegExp(
    r'\s*[-–—]\s*(?:from|original motion picture soundtrack|ost|soundtrack|remix|lofi|slowed|reverb|extended|version|acoustic|live|cover)\b.*$',
    caseSensitive: false,
  );
  static final RegExp _spaces = RegExp(r'\s+');
  static final RegExp _punctuation = RegExp(
    r'[\u0000-\u002F\u003A-\u0040\u005B-\u0060\u007B-\u00BF\u2000-\u206F\u2E00-\u2E7F]',
  );
  static final RegExp _artistSplit = RegExp(
    r'\s*(?:,|&|/|\bfeat\.?\b|\bft\.?\b|\bfeaturing\b)\s*',
    caseSensitive: false,
  );

  static String _cleanTitle(String value) {
    var text = value
        .replaceAll(_brackets, ' ')
        .replaceAll(_featuring, ' ')
        .replaceAll(_versionSuffix, ' ');
    text = _cleanText(text);
    return text;
  }

  static String _cleanText(String value) {
    final text = value
        .replaceAll(_brackets, ' ')
        .replaceAll(_spaces, ' ')
        .trim();
    return text;
  }

  static List<String> _splitArtists(String value) {
    final parts = value
        .split(_artistSplit)
        .map(_cleanText)
        .where((name) => name.isNotEmpty)
        .toList(growable: false);
    final filtered = parts
        .where((name) {
          final key = _normalize(name);
          return key.isNotEmpty &&
              key != 'unknown' &&
              key != 'unknown artist' &&
              key != 'various artists';
        })
        .toList(growable: false);
    return filtered;
  }

  static String _normalize(String value) {
    final text = value
        .toLowerCase()
        .replaceAll('&', ' and ')
        .replaceAll(_punctuation, ' ')
        .replaceAll(_spaces, ' ')
        .trim();
    return text;
  }
}

abstract final class LyricsMatcher {
  static const int minScore = 100;

  static LrclibPayload? best(List<LrclibPayload> candidates, Track track) {
    if (candidates.isEmpty) return null;
    final query = LyricsQuery.fromTrack(track);
    LrclibPayload? best;
    var bestScore = -1;
    for (final candidate in candidates) {
      final candidateScore = score(candidate, query);
      if (candidateScore > bestScore) {
        bestScore = candidateScore;
        best = candidate;
      }
    }
    return bestScore >= minScore ? best : null;
  }

  static int score(LrclibPayload candidate, LyricsQuery query) {
    final hasLyrics =
        (candidate.syncedLyrics?.trim().isNotEmpty ?? false) ||
        (candidate.plainLyrics?.trim().isNotEmpty ?? false);
    if (!hasLyrics || candidate.instrumental) return -1000;

    final candidateTitle = _normalize(candidate.trackName ?? '');
    final title = query.titleKey;
    var titleScore = 0;
    if (candidateTitle.isNotEmpty && title.isNotEmpty) {
      if (candidateTitle == title) {
        titleScore = 100;
      } else if (title.length >= 3 &&
          candidateTitle.length >= 3 &&
          (candidateTitle.contains(title) || title.contains(candidateTitle))) {
        titleScore = 60;
      }
    }
    if (titleScore == 0) return -1000;

    final candidateArtistKeys = _artistKeys(candidate.artistName ?? '');
    final queryArtistKeys = query.artistKeys;
    var artistScore = 0;
    if (candidateArtistKeys.isNotEmpty && queryArtistKeys.isNotEmpty) {
      final primary = queryArtistKeys.first;
      if (candidateArtistKeys.contains(primary)) {
        artistScore = 80;
      } else {
        var matches = 0;
        for (final key in queryArtistKeys) {
          if (candidateArtistKeys.contains(key)) matches++;
        }
        if (matches == 0) {
          for (final key in queryArtistKeys) {
            if (candidateArtistKeys.any(
              (candidateKey) =>
                  candidateKey.contains(key) || key.contains(candidateKey),
            )) {
              matches++;
            }
          }
        }
        artistScore = matches >= 2 ? 80 : matches * 40;
      }
    }
    if (queryArtistKeys.isNotEmpty &&
        candidateArtistKeys.isNotEmpty &&
        artistScore == 0) {
      return -1000;
    }

    var durationScore = 0;
    final candidateDuration = candidate.durationSeconds;
    if (query.durationSeconds > 0 && candidateDuration != null) {
      final diff = (query.durationSeconds - candidateDuration).abs();
      if (diff <= 2) {
        durationScore = 40;
      } else if (diff <= 5) {
        durationScore = 25;
      } else if (diff <= 10) {
        durationScore = 10;
      } else if (diff > 15) {
        return -1000;
      }
    }

    var albumScore = 0;
    final albumKey = query.albumKey;
    final candidateAlbum = _normalize(candidate.albumName ?? '');
    if (albumKey != null && candidateAlbum.isNotEmpty) {
      if (albumKey == candidateAlbum) {
        albumScore = 15;
      } else if (candidateAlbum.contains(albumKey) ||
          albumKey.contains(candidateAlbum)) {
        albumScore = 8;
      }
    }

    var lyricsScore = 0;
    if (candidate.syncedLyrics?.trim().isNotEmpty ?? false) lyricsScore += 10;
    if (candidate.hasWordSync) lyricsScore += 5;

    return titleScore +
        artistScore +
        durationScore +
        albumScore +
        lyricsScore;
  }

  static List<String> _artistKeys(String value) {
    return value
        .split(LyricsQuery._artistSplit)
        .map(_normalize)
        .where((key) => key.isNotEmpty)
        .toList(growable: false);
  }

  static String _normalize(String value) => LyricsQuery._normalize(value);
}

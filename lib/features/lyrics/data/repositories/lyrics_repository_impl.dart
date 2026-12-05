import 'dart:collection';

import 'package:fpdart/fpdart.dart';

import 'package:aura_music/core/error/error_messages.dart';
import 'package:aura_music/core/error/exceptions.dart';
import 'package:aura_music/core/error/failures.dart';
import 'package:aura_music/features/lyrics/data/datasources/lrclib_remote_data_source.dart';
import 'package:aura_music/features/lyrics/data/datasources/unison_remote_data_source.dart';
import 'package:aura_music/features/lyrics/data/lrc_parser.dart';
import 'package:aura_music/features/lyrics/data/lyrics_matcher.dart';
import 'package:aura_music/features/lyrics/data/ttml_parser.dart';
import 'package:aura_music/features/lyrics/domain/entities/lyrics.dart';
import 'package:aura_music/features/lyrics/domain/repositories/lyrics_repository.dart';
import 'package:aura_music/features/player/domain/entities/track.dart';

final class LyricsRepositoryImpl implements LyricsRepository {
  LyricsRepositoryImpl(this._lrclib, this._unison);

  final LrclibRemoteDataSource _lrclib;
  final UnisonRemoteDataSource _unison;
  final LinkedHashMap<String, _CachedLyrics> _cache = LinkedHashMap();
  static const int _cacheLimit = 30;

  @override
  Future<Either<Failure, Lyrics?>> forTrack(Track track) async {
    if (track.title.trim().isEmpty || track.id.startsWith('podcast:')) {
      return const Right(null);
    }

    final cached = _cache.remove(track.id);
    if (cached != null) {
      final reusable =
          cached.lyrics != null ||
          (track.duration.inSeconds > 0 &&
              cached.durationSeconds >= track.duration.inSeconds);
      if (reusable) {
        _cache[track.id] = cached;
        return Right(cached.lyrics);
      }
    }

    try {
      final lyrics = await _resolve(track);
      _store(track.id, lyrics, track.duration.inSeconds);
      return Right(lyrics);
    } on NetworkException catch (error) {
      return Left(NetworkFailure(error.message));
    } on ServerException catch (error) {
      return Left(ServerFailure(error.message));
    } on AppException catch (error) {
      return Left(UnknownFailure(error.message));
    } on Object {
      return const Left(UnknownFailure(ErrorMessages.generic));
    }
  }

  Future<Lyrics?> _resolve(Track track) async {
    final query = LyricsQuery.fromTrack(track);
    final artist = query.primaryArtist.isEmpty
        ? track.artist.trim()
        : query.primaryArtist;
    AppException? lastError;
    var providerAnswered = false;

    try {
      final payload = await _lrclib.fetch(
        trackName: query.title,
        artistName: artist,
        albumName: query.album,
        durationSeconds: query.durationSeconds,
      );
      providerAnswered = true;
      final lyrics = _buildExact(payload, query);
      if (lyrics != null) return lyrics;
    } on AppException catch (error) {
      lastError = error;
    } on Object {
      lastError = const ServerException(ErrorMessages.generic);
    }

    try {
      final candidates = <LrclibPayload>[];
      if (query.title.isNotEmpty && artist.isNotEmpty) {
        candidates.addAll(
          await _lrclib.search(
            trackName: query.title,
            artistName: artist,
            albumName: query.album,
          ),
        );
      }
      if (candidates.isEmpty) {
        candidates.addAll(await _lrclib.searchByQuery(query.searchQuery));
      }
      if (candidates.isEmpty) {
        candidates.addAll(await _lrclib.searchByQuery(query.title));
      }
      providerAnswered = true;
      final lyrics = _build(LyricsMatcher.best(candidates, track));
      if (lyrics != null) return lyrics;
    } on AppException catch (error) {
      lastError = error;
    } on Object {
      lastError = const ServerException(ErrorMessages.generic);
    }

    try {
      final fallback = await _unison.fetch(
        title: query.title,
        artist: artist,
        album: query.album,
        durationSeconds: query.durationSeconds,
      );
      providerAnswered = true;
      if (fallback == null) return null;
      if (fallback.format == 'ttml' ||
          TtmlParser.looksLikeTtml(fallback.lyrics)) {
        return TtmlParser.toLyrics(fallback.lyrics);
      }
      return LrcParser.build(synced: fallback.lyrics, plain: fallback.lyrics);
    } on AppException catch (error) {
      lastError = error;
    } on Object {
      lastError = const ServerException(ErrorMessages.generic);
    }

    if (!providerAnswered) throw lastError;
    return null;
  }

  Lyrics? _buildExact(LrclibPayload? payload, LyricsQuery query) {
    if (payload == null) return null;
    final hasMetadata =
        payload.trackName != null && payload.artistName != null;
    if (hasMetadata &&
        LyricsMatcher.score(payload, query) < LyricsMatcher.minScore) {
      return null;
    }
    return _build(payload);
  }

  Lyrics? _build(LrclibPayload? payload) {
    if (payload == null) return null;
    return LrcParser.build(
      synced: payload.syncedLyrics,
      plain: payload.plainLyrics,
    );
  }

  void _store(String id, Lyrics? lyrics, int durationSeconds) {
    _cache.remove(id);
    _cache[id] = _CachedLyrics(lyrics, durationSeconds);
    while (_cache.length > _cacheLimit) {
      _cache.remove(_cache.keys.first);
    }
  }
}

final class _CachedLyrics {
  const _CachedLyrics(this.lyrics, this.durationSeconds);

  final Lyrics? lyrics;
  final int durationSeconds;
}

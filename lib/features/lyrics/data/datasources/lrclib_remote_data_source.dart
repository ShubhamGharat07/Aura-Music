import 'package:dio/dio.dart';

import 'package:aura_music/core/error/error_messages.dart';
import 'package:aura_music/core/error/exceptions.dart';

/// LRCLIB client (data layer only). `GET /api/get` returns synced + plain
/// lyrics; `GET /api/search` finds close matches when the exact call misses.
/// A 404 means "no lyrics" (not an error).

/// Raw LRCLIB payload (subsets of the API response).
final class LrclibPayload {
  /// Creates a payload.
  const LrclibPayload({
    this.syncedLyrics,
    this.plainLyrics,
    this.trackName,
    this.artistName,
    this.albumName,
    this.durationSeconds,
    this.instrumental = false,
    this.hasWordSync = false,
  });

  /// LRC-format synced lyrics, if present.
  final String? syncedLyrics;

  /// Unsynced plain lyrics, if present.
  final String? plainLyrics;

  /// Matched track title reported by the API.
  final String? trackName;

  /// Matched artist reported by the API.
  final String? artistName;

  /// Matched album reported by the API.
  final String? albumName;

  /// Matched duration in seconds reported by the API.
  final int? durationSeconds;

  /// Whether LRCLIB marks the track as instrumental.
  final bool instrumental;

  /// Whether word-level timing is available.
  final bool hasWordSync;
}

/// Thin wrapper over the LRCLIB REST API.
final class LrclibRemoteDataSource {
  /// Creates the data source.
  const LrclibRemoteDataSource(this._dio);

  final Dio _dio;

  /// Fetches lyrics for a track, or null when the API returns 404.
  Future<LrclibPayload?> fetch({
    required String trackName,
    required String artistName,
    String? albumName,
    int? durationSeconds,
  }) async {
    final data = await _request('/api/get', {
      'track_name': trackName,
      'artist_name': artistName,
      if (albumName != null && albumName.isNotEmpty) 'album_name': albumName,
      if (durationSeconds != null && durationSeconds > 0)
        'duration': durationSeconds,
    });
    if (data is! Map<String, dynamic>) return null;
    return _parse(data);
  }

  /// Searches LRCLIB for close matches (used when [fetch] misses).
  Future<List<LrclibPayload>> search({
    required String trackName,
    required String artistName,
    String? albumName,
  }) async {
    final data = await _request('/api/search', {
      'track_name': trackName,
      'artist_name': artistName,
      if (albumName != null && albumName.isNotEmpty) 'album_name': albumName,
    });
    return _parseList(data);
  }

  /// Searches LRCLIB with a free-text query.
  Future<List<LrclibPayload>> searchByQuery(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <LrclibPayload>[];
    final data = await _request('/api/search', {'q': trimmed});
    return _parseList(data);
  }

  List<LrclibPayload> _parseList(Object? data) {
    if (data is! List) return const <LrclibPayload>[];
    return data
        .whereType<Map<String, dynamic>>()
        .map(_parse)
        .toList(growable: false);
  }

  LrclibPayload _parse(Map<String, dynamic> data) => LrclibPayload(
    syncedLyrics: data['syncedLyrics'] as String?,
    plainLyrics: data['plainLyrics'] as String?,
    trackName: data['trackName'] as String?,
    artistName: data['artistName'] as String?,
    albumName: data['albumName'] as String?,
    durationSeconds: (data['duration'] as num?)?.round(),
    instrumental: data['instrumental'] == true,
    hasWordSync: data['hasWordSync'] == true,
  );

  Future<Object?> _request(
    String path,
    Map<String, dynamic> queryParameters,
  ) async {
    try {
      final response = await _dio.get<Object?>(
        path,
        queryParameters: queryParameters,
      );
      return response.data;
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) return null;
      throw _mapError(error);
    }
  }

  AppException _mapError(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.unknown:
        return const NetworkException(ErrorMessages.offline);
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const NetworkException(ErrorMessages.timeout);
      case DioExceptionType.badResponse:
      case DioExceptionType.transformTimeout:
        return ServerException(
          ErrorMessages.server,
          statusCode: error.response?.statusCode,
        );
      case DioExceptionType.cancel:
      case DioExceptionType.badCertificate:
        return const ServerException(ErrorMessages.generic);
    }
  }
}

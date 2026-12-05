import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:aura_music/core/error/error_messages.dart';
import 'package:aura_music/features/lyrics/domain/entities/lyrics.dart';
import 'package:aura_music/features/lyrics/domain/usecases/get_lyrics.dart';
import 'package:aura_music/features/player/domain/entities/track.dart';

enum LyricsStatus {
  idle,
  loading,
  ready,
  empty,
  error,
}

final class LyricsState extends Equatable {
  const LyricsState({
    this.status = LyricsStatus.idle,
    this.trackId,
    this.lyrics,
    this.error,
  });

  final LyricsStatus status;
  final String? trackId;
  final Lyrics? lyrics;
  final String? error;

  @override
  List<Object?> get props => [status, trackId, lyrics, error];
}

final class LyricsCubit extends Cubit<LyricsState> {
  LyricsCubit(this._getLyrics) : super(const LyricsState());

  final GetLyrics _getLyrics;
  int _generation = 0;
  Track? _lastTrack;

  Future<void> load(Track track, {bool force = false}) async {
    _lastTrack = track;
    if (track.title.trim().isEmpty) {
      _generation++;
      emit(const LyricsState());
      return;
    }
    if (!force &&
        state.trackId == track.id &&
        (state.status == LyricsStatus.loading ||
            state.status == LyricsStatus.ready ||
            state.status == LyricsStatus.empty)) {
      return;
    }

    final generation = ++_generation;
    emit(LyricsState(status: LyricsStatus.loading, trackId: track.id));

    try {
      final result = await _getLyrics(track);
      if (generation != _generation) return;
      result.fold(
        (failure) => emit(
          LyricsState(
            status: LyricsStatus.error,
            trackId: track.id,
            error: failure.message,
          ),
        ),
        (lyrics) {
          if (lyrics == null || lyrics.isEmpty) {
            emit(LyricsState(status: LyricsStatus.empty, trackId: track.id));
          } else {
            emit(
              LyricsState(
                status: LyricsStatus.ready,
                trackId: track.id,
                lyrics: lyrics,
              ),
            );
          }
        },
      );
    } on Object {
      if (generation != _generation) return;
      emit(
        LyricsState(
          status: LyricsStatus.error,
          trackId: track.id,
          error: ErrorMessages.generic,
        ),
      );
    }
  }

  Future<void> retry() async {
    final track = _lastTrack;
    if (track == null) return;
    await load(track, force: true);
  }
}

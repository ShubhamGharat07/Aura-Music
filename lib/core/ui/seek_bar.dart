import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import 'package:aura_music/core/theme/colors.dart';
import 'package:aura_music/core/theme/tokens.dart';
import 'package:aura_music/core/utils/formatters.dart';

const double _trackHeight = 3;
const double _trackHeightActive = 4;
const double _thumbRadius = 4;
const double _thumbRadiusActive = 8;
const double _haloRadius = 14;
const double _haloAlpha = 0.12;
const double _edgeInset = 8;
const double _hitHeight = 36;
const double _pendingSeekTolerance = 0.01;
const double _pendingSeekProgress = 0.25;
const Duration _pendingSeekTimeout = Duration(seconds: 1);

/// Clean, responsive seek bar (PRD 4.1 + 8.3).
///
/// Features:
/// - Smooth straight active, buffered, and inactive tracks.
/// - Tactile thumb feedback on touch.
/// - High-performance repaint boundary scoped to progress updates only.
final class SeekBar extends HookWidget {
  /// Creates a seek bar.
  const SeekBar({
    super.key,
    required this.position,
    required this.duration,
    this.buffered,
    this.onSeek,
    this.showLabels = true,
    this.accent,
    this.isPlaying = true,
    this.waveAmplitude = 0.0,
  });

  /// Playback position notifier (owned by the player service/BLoC).
  final ValueListenable<Duration> position;

  /// Track total duration.
  final Duration duration;

  /// Optional buffered-position notifier.
  final ValueListenable<Duration>? buffered;

  /// Called with the final position when the user releases the thumb.
  final ValueChanged<Duration>? onSeek;

  /// Shows the elapsed / total labels.
  final bool showLabels;

  /// Accent colour (defaults to the theme primary).
  final Color? accent;

  /// Kept for API backwards-compatibility with player layouts.
  final bool isPlaying;

  /// Kept for API backwards-compatibility.
  final double waveAmplitude;

  @override
  Widget build(BuildContext context) {
    final color = accent ?? Theme.of(context).colorScheme.primary;
    final totalMs = duration.inMilliseconds == 0 ? 1 : duration.inMilliseconds;
    final drag = useValueNotifier<double?>(null);
    final pending = useValueNotifier<double?>(null);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SeekTrack(
          position: position,
          buffered: buffered,
          duration: duration,
          accent: color,
          drag: drag,
          pending: pending,
          totalMs: totalMs,
          reduceMotion: reduceMotion,
          onSeek: onSeek,
        ),
        if (showLabels)
          _SeekLabels(
            position: position,
            duration: duration,
            drag: drag,
            pending: pending,
            totalMs: totalMs,
            reduceMotion: reduceMotion,
          ),
      ],
    );
  }
}

/// Interactive track + thumb with smooth linear progress.
final class _SeekTrack extends HookWidget {
  const _SeekTrack({
    required this.position,
    required this.buffered,
    required this.duration,
    required this.accent,
    required this.drag,
    required this.pending,
    required this.totalMs,
    required this.reduceMotion,
    this.onSeek,
  });

  final ValueListenable<Duration> position;
  final ValueListenable<Duration>? buffered;
  final Duration duration;
  final Color accent;
  final ValueNotifier<double?> drag;
  final ValueNotifier<double?> pending;
  final int totalMs;
  final bool reduceMotion;
  final ValueChanged<Duration>? onSeek;

  @override
  Widget build(BuildContext context) {
    final thumbScaleController = useAnimationController(
      duration: AppDurations.fast,
    );
    final pendingTimer = useRef<Timer?>(null);
    final seekBaseline = useRef<double?>(null);

    void clearPending() {
      pendingTimer.value?.cancel();
      pendingTimer.value = null;
      seekBaseline.value = null;
      pending.value = null;
    }

    useEffect(() {
      clearPending();
      return null;
    }, [duration]);

    useEffect(() {
      void onDragChanged() {
        final active = drag.value != null;
        if (reduceMotion) {
          thumbScaleController.value = active ? 1 : 0;
          return;
        }
        thumbScaleController.animateTo(active ? 1 : 0, curve: AppCurves.out);
      }

      drag.addListener(onDragChanged);
      onDragChanged();
      return () => drag.removeListener(onDragChanged);
    }, [drag, reduceMotion, thumbScaleController]);

    useEffect(() {
      void onPositionChanged() {
        final target = pending.value;
        if (target == null) return;
        final actual = position.value.inMilliseconds / totalMs;
        final baseline = seekBaseline.value ?? 0;
        final targetDelta = target - baseline;
        final actualDelta = actual - baseline;
        final nearTarget = (actual - target).abs() <= _pendingSeekTolerance;
        final movedTowardTarget =
            targetDelta.abs() > 0 &&
            actualDelta.sign == targetDelta.sign &&
            actualDelta.abs() >= targetDelta.abs() * _pendingSeekProgress;
        if (nearTarget || movedTowardTarget) {
          clearPending();
        }
      }

      position.addListener(onPositionChanged);
      return () => position.removeListener(onPositionChanged);
    }, [position, totalMs]);

    useEffect(() {
      return () {
        pendingTimer.value?.cancel();
      };
    }, const []);

    final repaint = useMemoized(
      () => Listenable.merge([
        position,
        ?buffered,
        drag,
        pending,
        thumbScaleController,
      ]),
      [position, buffered, drag, pending, thumbScaleController],
    );

    void begin(double ratio) {
      clearPending();
      drag.value = ratio.clamp(0.0, 1.0).toDouble();
    }

    void commit(double ratio) {
      final target = ratio.clamp(0.0, 1.0).toDouble();
      drag.value = null;
      if (onSeek == null) {
        clearPending();
        return;
      }
      pendingTimer.value?.cancel();
      seekBaseline.value = (position.value.inMilliseconds / totalMs)
          .clamp(0.0, 1.0)
          .toDouble();
      pending.value = target;
      pendingTimer.value = Timer(_pendingSeekTimeout, () {
        if (pending.value == target) {
          clearPending();
        }
      });
      onSeek?.call(Duration(milliseconds: (target * totalMs).round()));
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final trackWidth = (width - _edgeInset * 2)
            .clamp(0.0, double.infinity)
            .toDouble();
        double ratioOf(Offset local) => trackWidth <= 0
            ? 0
            : ((local.dx - _edgeInset) / trackWidth).clamp(0.0, 1.0).toDouble();
        Duration clamp(Duration value) => value < Duration.zero
            ? Duration.zero
            : (value > duration ? duration : value);
        void nudge(Duration delta) =>
            commit(clamp(position.value + delta).inMilliseconds / totalMs);
        final value = position.value;

        return Semantics(
          slider: true,
          enabled: onSeek != null,
          label: 'Playback position',
          value: formatDuration(value),
          increasedValue: formatDuration(
            clamp(value + const Duration(seconds: 10)),
          ),
          decreasedValue: formatDuration(
            clamp(value - const Duration(seconds: 10)),
          ),
          onIncrease: onSeek == null
              ? null
              : () => nudge(const Duration(seconds: 10)),
          onDecrease: onSeek == null
              ? null
              : () => nudge(const Duration(seconds: -10)),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: onSeek == null
                ? null
                : (details) => begin(ratioOf(details.localPosition)),
            onTapUp: onSeek == null
                ? null
                : (details) => commit(ratioOf(details.localPosition)),
            onTapCancel: () => drag.value = null,
            onHorizontalDragStart: onSeek == null
                ? null
                : (details) => begin(ratioOf(details.localPosition)),
            onHorizontalDragUpdate: onSeek == null
                ? null
                : (details) => drag.value = ratioOf(details.localPosition),
            onHorizontalDragEnd: onSeek == null
                ? null
                : (_) {
                    final value = drag.value;
                    if (value != null) {
                      commit(value);
                    }
                  },
            onHorizontalDragCancel: () => drag.value = null,
            child: SizedBox(
              height: _hitHeight,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _SeekPainter(
                    position: position,
                    buffered: buffered,
                    duration: duration,
                    accent: accent,
                    drag: drag,
                    pending: pending,
                    thumbProgress: thumbScaleController,
                    repaint: repaint,
                  ),
                  size: Size(width, _hitHeight),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

final class _SeekPainter extends CustomPainter {
  const _SeekPainter({
    required this.position,
    required this.buffered,
    required this.duration,
    required this.accent,
    required this.drag,
    required this.pending,
    required this.thumbProgress,
    required this.repaint,
  }) : super(repaint: repaint);

  final ValueListenable<Duration> position;
  final ValueListenable<Duration>? buffered;
  final Duration duration;
  final Color accent;
  final ValueNotifier<double?> drag;
  final ValueNotifier<double?> pending;
  final ValueListenable<double> thumbProgress;
  final Listenable repaint;

  @override
  void paint(Canvas canvas, Size size) {
    final totalMs = duration.inMilliseconds == 0 ? 1 : duration.inMilliseconds;
    final ratio =
        drag.value ??
        pending.value ??
        (position.value.inMilliseconds / totalMs);
    final progress = ratio.clamp(0.0, 1.0).toDouble();
    final bufferedProgress = buffered == null
        ? progress
        : (buffered!.value.inMilliseconds / totalMs)
              .clamp(progress, 1.0)
              .toDouble();
    final thumb = thumbProgress.value.clamp(0.0, 1.0).toDouble();
    final trackHeight =
        _trackHeight + (_trackHeightActive - _trackHeight) * thumb;
    final thumbRadius =
        _thumbRadius + (_thumbRadiusActive - _thumbRadius) * thumb;
    final left = _edgeInset;
    final right = size.width - _edgeInset;
    final trackWidth = (right - left).clamp(0.0, double.infinity).toDouble();
    final cy = size.height / 2;
    final progressX = left + trackWidth * progress;
    final activeWidth = progressX - left;
    final radius = Radius.circular(trackHeight / 2);

    final background = Paint()..color = Colors.white.withValues(alpha: 0.10);
    final bufferedPaint = Paint()..color = Colors.white.withValues(alpha: 0.22);
    final active = Paint()..color = accent;

    if (progressX < right) {
      final inactiveRect = Rect.fromLTWH(
        progressX,
        cy - trackHeight / 2,
        right - progressX,
        trackHeight,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(inactiveRect, radius),
        background,
      );
    }

    final bufferedX = left + trackWidth * bufferedProgress;
    if (bufferedX > progressX) {
      final bufferedRect = Rect.fromLTWH(
        progressX,
        cy - trackHeight / 2,
        bufferedX - progressX,
        trackHeight,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(bufferedRect, radius),
        bufferedPaint,
      );
    }

    if (activeWidth > 0) {
      final activeRect = Rect.fromLTWH(
        left,
        cy - trackHeight / 2,
        activeWidth,
        trackHeight,
      );
      canvas.drawRRect(RRect.fromRectAndRadius(activeRect, radius), active);
    }

    if (thumb > 0) {
      final haloRadius = thumbRadius + (_haloRadius - thumbRadius) * thumb;
      final halo = Paint()
        ..color = accent.withValues(alpha: _haloAlpha * thumb);
      canvas.drawCircle(Offset(progressX, cy), haloRadius, halo);
    }

    canvas.drawCircle(Offset(progressX, cy), thumbRadius, active);
  }

  @override
  bool shouldRepaint(_SeekPainter oldDelegate) =>
      oldDelegate.accent != accent ||
      oldDelegate.duration != duration ||
      oldDelegate.position != position ||
      oldDelegate.buffered != buffered ||
      oldDelegate.drag != drag ||
      oldDelegate.pending != pending ||
      oldDelegate.thumbProgress != thumbProgress;
}

/// Elapsed / total labels. Listens to the same drag notifier as the track so
/// dragging updates the time without rebuilding the player layout.
final class _SeekLabels extends HookWidget {
  const _SeekLabels({
    required this.position,
    required this.duration,
    required this.drag,
    required this.pending,
    required this.totalMs,
    required this.reduceMotion,
  });

  final ValueListenable<Duration> position;
  final Duration duration;
  final ValueNotifier<double?> drag;
  final ValueNotifier<double?> pending;
  final int totalMs;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final animation = useMemoized(
      () => Listenable.merge([position, drag, pending]),
      [position, drag, pending],
    );
    final base = Theme.of(context).textTheme.labelSmall ?? const TextStyle();
    final style = base.copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final ratio = drag.value ?? pending.value;
        final current = ratio == null
            ? position.value
            : Duration(milliseconds: (ratio * totalMs).round());
        final active = ratio != null;
        final color = active ? AppColors.textPrimary : AppColors.textSecondary;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: _edgeInset),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              AnimatedDefaultTextStyle(
                duration: reduceMotion ? Duration.zero : AppDurations.fast,
                curve: AppCurves.out,
                style: style.copyWith(color: color),
                child: Text(formatDuration(current)),
              ),
              Text(
                formatDuration(duration),
                style: style.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ),
        );
      },
    );
  }
}

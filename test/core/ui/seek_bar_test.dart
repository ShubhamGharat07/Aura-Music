import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aura_music/core/ui/seek_bar.dart';

Widget _harness({
  required ValueListenable<Duration> position,
  ValueListenable<Duration>? buffered,
  Duration duration = const Duration(minutes: 2),
  ValueChanged<Duration>? onSeek,
  bool reduceMotion = false,
}) {
  return MaterialApp(
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              child: SeekBar(
                position: position,
                buffered: buffered,
                duration: duration,
                onSeek: onSeek,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

double _trackX(Rect rect, double fraction) =>
    rect.left + 8 + (rect.width - 16) * fraction;

double _trackY(Rect rect) => rect.top + 18;

void main() {
  testWidgets(
    'tap seeks to the tapped fraction and reports buffered progress',
    (tester) async {
      final position = ValueNotifier<Duration>(Duration.zero);
      final buffered = ValueNotifier<Duration>(const Duration(seconds: 60));
      final seeks = <Duration>[];

      await tester.pumpWidget(
        _harness(position: position, buffered: buffered, onSeek: seeks.add),
      );

      expect(find.text('0:00'), findsOneWidget);
      expect(find.text('2:00'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final rect = tester.getRect(find.byType(SeekBar));
      await tester.tapAt(Offset(_trackX(rect, 0.25), _trackY(rect)));
      await tester.pump();

      expect(seeks, hasLength(1));
      expect(seeks.single.inSeconds, closeTo(30, 1));

      position.value = const Duration(seconds: 45);
      await tester.pump();
      expect(find.text('0:45'), findsOneWidget);

      position.dispose();
      buffered.dispose();
    },
  );

  testWidgets('dragging follows the finger and commits on release', (
    tester,
  ) async {
    final position = ValueNotifier<Duration>(Duration.zero);
    final seeks = <Duration>[];

    await tester.pumpWidget(_harness(position: position, onSeek: seeks.add));

    final rect = tester.getRect(find.byType(SeekBar));
    final gesture = await tester.startGesture(
      Offset(_trackX(rect, 0.2), _trackY(rect)),
    );
    await gesture.moveTo(Offset(_trackX(rect, 0.6), _trackY(rect)));
    await tester.pump();

    expect(find.text('1:12'), findsOneWidget);

    await gesture.up();
    await tester.pump();

    expect(seeks, hasLength(1));
    expect(seeks.single.inSeconds, closeTo(72, 1));

    position.dispose();
  });

  testWidgets('released seek holds the target until position confirms', (
    tester,
  ) async {
    final position = ValueNotifier<Duration>(Duration.zero);
    final seeks = <Duration>[];

    await tester.pumpWidget(_harness(position: position, onSeek: seeks.add));

    final rect = tester.getRect(find.byType(SeekBar));
    final gesture = await tester.startGesture(
      Offset(_trackX(rect, 0.25), _trackY(rect)),
    );
    await gesture.moveTo(Offset(_trackX(rect, 0.5), _trackY(rect)));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(seeks, hasLength(1));
    expect(seeks.single.inSeconds, closeTo(60, 1));
    expect(find.text('1:00'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('1:00'), findsOneWidget);

    position.value = const Duration(minutes: 1);
    await tester.pump();
    expect(find.text('1:00'), findsOneWidget);

    position.value = const Duration(seconds: 45);
    await tester.pump();
    expect(find.text('0:45'), findsOneWidget);

    position.dispose();
  });

  testWidgets('pending seek clears after timeout when position never moves', (
    tester,
  ) async {
    final position = ValueNotifier<Duration>(Duration.zero);
    final seeks = <Duration>[];

    await tester.pumpWidget(_harness(position: position, onSeek: seeks.add));

    final rect = tester.getRect(find.byType(SeekBar));
    final gesture = await tester.startGesture(
      Offset(_trackX(rect, 0.25), _trackY(rect)),
    );
    await gesture.moveTo(Offset(_trackX(rect, 0.5), _trackY(rect)));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(find.text('1:00'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('0:00'), findsOneWidget);

    position.dispose();
  });

  testWidgets('reduced motion seeks without throwing', (tester) async {
    final position = ValueNotifier<Duration>(Duration.zero);
    final seeks = <Duration>[];

    await tester.pumpWidget(
      _harness(position: position, onSeek: seeks.add, reduceMotion: true),
    );

    final rect = tester.getRect(find.byType(SeekBar));
    await tester.tapAt(Offset(_trackX(rect, 0.5), _trackY(rect)));
    await tester.pump();

    expect(seeks, hasLength(1));
    expect(seeks.single.inSeconds, closeTo(60, 1));
    expect(tester.takeException(), isNull);

    position.dispose();
  });
}

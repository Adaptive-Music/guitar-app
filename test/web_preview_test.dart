import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/main.dart' as app;
import 'package:flutter_application_1/widgets/guitar_strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('web preview starts, changes chords, and saves settings',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(0.8)),
      child: const app.MyApp(),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Web preview (no audio or MIDI) - Default Song'),
        findsOneWidget);
    expect(tester.widget<app.HomeScreen>(find.byType(app.HomeScreen))
        .chordState.currentChordIndex, 0);

    final strings = tester.state<GuitarStringsState>(find.byType(GuitarStrings));
    final stringBox = find.descendant(
        of: find.byType(GuitarStrings), matching: find.byType(AnimatedContainer))
        .first;
    final inactiveColor =
        (tester.widget<AnimatedContainer>(stringBox).decoration! as BoxDecoration)
            .color;
    strings.playStringNote(0, 127);
    await tester.pump();
    expect(
        (tester.widget<AnimatedContainer>(stringBox).decoration! as BoxDecoration)
            .color,
        isNot(inactiveColor));
    strings.stopStringNote(0);
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(tester.widget<app.HomeScreen>(find.byType(app.HomeScreen))
        .chordState.currentChordIndex, 1);

    await tester.tap(find.byTooltip('Go to Settings'));
    await tester.pumpAndSettle();
    final midiButton = find.ancestor(
        of: find.byTooltip('MIDI unavailable on web'),
        matching: find.byType(IconButton));
    expect(tester.widget<IconButton>(midiButton).onPressed, isNull);
    await tester.tap(find.byTooltip('Save and Close'));
    await tester.pumpAndSettle();
    expect(find.byType(app.HomeScreen), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('savedSongs'), isNotNull);
    expect(tester.takeException(), isNull);
  }, skip: !kIsWeb);
}

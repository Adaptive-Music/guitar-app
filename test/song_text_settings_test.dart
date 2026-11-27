import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/page/settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('imports and persists a single read-only progression',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'savedSongs': jsonEncode({
        'Original': {
          'progressions': {
            'Default': [
              {'key': 'C', 'type': 'major'}
            ],
          },
          'order': ['Default'],
        },
      }),
      'currentSongName': 'Original',
      'currentProgressionName': 'Default',
    });
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter_midi_pro'), (call) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('flutter_midi_pro'), null));

    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(0.8)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => SettingsPage(prefs: prefs, sfID: 0)),
          ),
          child: const Text('Open settings'),
        ),
      ),
    ));
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Import song text'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Song name'), 'Song');
    await tester.enterText(
        find.widgetWithText(TextField, 'Paste chords and lyrics'),
        '[Verse]\nC F#m7b5\nLyrics');
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(find.text('Unsupported chord "F#m7b5".'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextField, 'Paste chords and lyrics'),
        'Ignored\n[Verse]\nC   G/B\nSome lyrics\n[Chorus]\nAm\nMore lyrics');
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();

    expect(find.text('Imported song chords cannot be edited.'), findsOneWidget);
    final addChord = find.ancestor(
        of: find.byTooltip('Add Chord'), matching: find.byType(IconButton));
    final addProgression = find.ancestor(
        of: find.byTooltip('Add Progression'),
        matching: find.byType(IconButton));
    expect(tester.widget<IconButton>(addChord).onPressed, isNull);
    expect(tester.widget<IconButton>(addProgression).onPressed, isNull);
    await tester.tap(find.byTooltip('Transpose up one semitone'));
    await tester.tap(find.byTooltip('Save and Close'));
    await tester.pumpAndSettle();

    final songs = jsonDecode(prefs.getString('savedSongs')!) as Map;
    final song = songs['Song'] as Map;
    expect(song['songText'],
        '[Verse]\nC   G/B\nSome lyrics\n[Chorus]\nAm\nMore lyrics');
    expect(song['order'], ['Default']);
    expect(song['transposition'], 1);
    expect(song['progressions']['Default'], [
      {'key': 'C', 'type': 'major'},
      {'key': 'G', 'type': 'major'},
      {'key': 'A', 'type': 'minor'},
    ]);

    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    expect(find.text('Imported song chords cannot be edited.'), findsOneWidget);
    expect(find.text('+1'), findsOneWidget);

    await tester.tap(find.byTooltip('Duplicate Song'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save and Close'));
    await tester.pumpAndSettle();
    final savedAgain = jsonDecode(prefs.getString('savedSongs')!) as Map;
    expect(savedAgain['Song (Copy)'], savedAgain['Song']);
  });
}

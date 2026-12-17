import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/main.dart' as app;
import 'package:flutter_application_1/special/enums.dart';
import 'package:flutter_application_1/widgets/guitar_strings.dart';
import 'package:flutter_midi_pro/flutter_midi_pro.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeMidiPlayer extends MidiPro {
  bool failLoad = false;
  final notesOn = <int>[];
  final notesOff = <int>[];
  int? selectedProgram;

  @override
  Future<int> loadSoundfont({
    required String path,
    required int bank,
    required int program,
  }) async {
    if (failLoad) throw StateError('Soundfont unavailable');
    selectedProgram = program;
    return 1;
  }

  @override
  Future<void> playNote({
    int channel = 0,
    required int key,
    required int velocity,
    required int sfId,
  }) async {
    notesOn.add(key);
  }

  @override
  Future<void> stopNote({
    int channel = 0,
    required int key,
    required int sfId,
  }) async {
    notesOff.add(key);
  }

  @override
  Future<void> selectInstrument({
    required int sfId,
    required int program,
    int channel = 0,
    int bank = 0,
  }) async {
    selectedProgram = program;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  testWidgets('shows an audio initialization failure', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final oldHandler = FlutterError.onError;
    FlutterErrorDetails? reportedError;
    FlutterError.onError = (error) => reportedError = error;
    addTearDown(() => FlutterError.onError = oldHandler);

    await tester.pumpWidget(
      app.MyApp(midiPlayer: FakeMidiPlayer()..failLoad = true),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not load audio:'), findsOneWidget);
    expect(reportedError?.exception, isA<StateError>());
  }, skip: !kIsWeb);

  testWidgets('web starts, plays notes, changes chords, and saves settings', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final midiPlayer = FakeMidiPlayer();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(0.8)),
        child: app.MyApp(midiPlayer: midiPlayer),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('MIDI unavailable on web - Default Song'), findsOneWidget);
    expect(midiPlayer.selectedProgram, 24);
    expect(
      tester
          .widget<app.HomeScreen>(find.byType(app.HomeScreen))
          .chordState
          .currentChordIndex,
      0,
    );

    final strings = tester.state<GuitarStringsState>(
      find.byType(GuitarStrings),
    );
    final stringBox = find
        .descendant(
          of: find.byType(GuitarStrings),
          matching: find.byType(AnimatedContainer),
        )
        .first;
    final inactiveColor =
        (tester.widget<AnimatedContainer>(stringBox).decoration!
                as BoxDecoration)
            .color;
    strings.playStringNote(0, 127);
    await tester.pump();
    expect(
      (tester.widget<AnimatedContainer>(stringBox).decoration! as BoxDecoration)
          .color,
      isNot(inactiveColor),
    );
    strings.stopStringNote(0);
    await tester.pump();
    expect(midiPlayer.notesOn, [36]);
    expect(midiPlayer.notesOff, [36]);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<app.HomeScreen>(find.byType(app.HomeScreen))
          .chordState
          .currentChordIndex,
      1,
    );

    await tester.tap(find.byTooltip('Go to Settings'));
    await tester.pumpAndSettle();
    final midiButton = find.ancestor(
      of: find.byTooltip('MIDI unavailable on web'),
      matching: find.byType(IconButton),
    );
    expect(tester.widget<IconButton>(midiButton).onPressed, isNull);
    final instruments = find.byType(DropdownButtonFormField<Instrument>);
    await tester.ensureVisible(instruments);
    await tester.tap(instruments);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Piano').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save and Close'));
    await tester.pumpAndSettle();
    expect(find.byType(app.HomeScreen), findsOneWidget);
    expect(midiPlayer.selectedProgram, 2);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('savedSongs'), isNotNull);
    expect(tester.takeException(), isNull);
  }, skip: !kIsWeb);
}

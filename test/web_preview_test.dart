import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/main.dart' as app;
import 'package:flutter_application_1/special/enums.dart';
import 'package:flutter_application_1/widgets/guitar_strings.dart';
import 'package:flutter_midi_pro/flutter_midi_pro.dart';
import 'package:flutter_midi_command/flutter_midi_command.dart';
import 'package:flutter_midi_command_web/flutter_midi_command_web.dart';
// The web implementation exposes its injectable backend in this library.
// ignore: implementation_imports
import 'package:flutter_midi_command_web/src/web_midi_backend.dart';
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

class FakeWebMidiBackend implements WebMidiBackend {
  final changes = StreamController<WebMidiStateChange>.broadcast();
  final inputs = <WebMidiPortInfo>[];
  final callbacks = <String, WebMidiMessageCallback>{};
  Object? failure;
  int initializationCount = 0;

  @override
  Future<void> initialize() async {
    initializationCount++;
    if (failure case final error?) throw error;
  }

  @override
  Stream<WebMidiStateChange> get onStateChanged => changes.stream;

  @override
  Future<List<WebMidiPortInfo>> listInputs() async => List.of(inputs);

  @override
  Future<List<WebMidiPortInfo>> listOutputs() async => [];

  @override
  Future<void> openInput(
    String portId,
    WebMidiMessageCallback onMessage,
  ) async {
    callbacks[portId] = onMessage;
  }

  @override
  Future<void> closeInput(String portId) async => callbacks.remove(portId);

  @override
  Future<void> openOutput(String portId) async {}

  @override
  Future<void> closeOutput(String portId) async {}

  @override
  void send(String outputPortId, Uint8List data, {int? timestamp}) {}

  @override
  void dispose() {}
}

void main() {
  late FakeWebMidiBackend backend;
  setUp(() {
    MidiCommand.resetForTest();
    backend = FakeWebMidiBackend();
    MidiCommand.setPlatformOverride(FlutterMidiCommandWeb(backend: backend));
  });
  tearDown(() async {
    MidiCommand.resetForTest();
    await backend.changes.close();
  });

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

    expect(find.text('Not connected - Default Song'), findsOneWidget);
    expect(backend.initializationCount, 0);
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
      of: find.byTooltip('Connection'),
      matching: find.byType(IconButton),
    );
    expect(tester.widget<IconButton>(midiButton).onPressed, isNotNull);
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

  testWidgets('connects web MIDI and routes note on and off', (tester) async {
    SharedPreferences.setMockInitialValues({});
    backend.inputs.add(
      const WebMidiPortInfo(
        id: 'input-1',
        name: 'Test Guitar',
        manufacturer: 'Test',
        connected: true,
      ),
    );
    final player = FakeMidiPlayer();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(0.8)),
        child: app.MyApp(midiPlayer: player),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Go to Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Connection'));
    await tester.pumpAndSettle();
    expect(find.text('Test Guitar'), findsOneWidget);
    await tester.tap(find.text('Connect'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(backend.callbacks, contains('input-1'));
    await tester.tap(find.byTooltip('Close').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save and Close'));
    await tester.pumpAndSettle();
    expect(find.text('Default Song'), findsOneWidget);

    backend.callbacks['input-1']!(Uint8List.fromList([0x90, 40, 100]), 0);
    await tester.pump();
    backend.callbacks['input-1']!(Uint8List.fromList([0x90, 40, 0]), 0);
    await tester.pump();
    backend.callbacks['input-1']!(Uint8List.fromList([0x90, 40]), 0);
    await tester.pump();
    expect(player.notesOn, [36]);
    expect(player.notesOff, [36]);

    final port = backend.inputs.removeAt(0);
    backend.changes.add(
      const WebMidiStateChange(
        type: WebMidiStateChangeType.disconnected,
        portId: 'input-1',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(backend.callbacks, isEmpty);
    expect(find.text('Not connected - Default Song'), findsOneWidget);

    backend.inputs.add(port);
    backend.changes.add(
      const WebMidiStateChange(
        type: WebMidiStateChangeType.connected,
        portId: 'input-1',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(backend.callbacks, contains('input-1'));
    backend.callbacks['input-1']!(Uint8List.fromList([0x80, 40, 0]), 0);
    await tester.pump();
    expect(player.notesOff, [36, 36]);
    expect(tester.takeException(), isNull);
  }, skip: !kIsWeb);

  testWidgets('shows denied MIDI access without blocking the app', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    backend.failure = StateError('permission denied');
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(0.8)),
        child: app.MyApp(midiPlayer: FakeMidiPlayer()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Go to Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Connection'));
    await tester.pumpAndSettle();
    expect(find.text('MIDI access failed'), findsOneWidget);
    expect(find.textContaining('permission denied'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    backend.failure = null;
    await tester.tap(find.byTooltip('Connection'));
    await tester.pumpAndSettle();
    expect(find.text('No MIDI devices found'), findsOneWidget);
    await tester.tap(find.byTooltip('Close').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Save and Close'));
    await tester.pumpAndSettle();
    expect(find.byType(app.HomeScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: !kIsWeb);

  testWidgets('reconnects a saved device after web MIDI access is granted', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'selectedMidiDevices': ['Test Guitar'],
    });
    backend.inputs.add(
      const WebMidiPortInfo(
        id: 'input-1',
        name: 'Test Guitar',
        manufacturer: 'Test',
        connected: true,
      ),
    );
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(0.8)),
        child: app.MyApp(midiPlayer: FakeMidiPlayer()),
      ),
    );
    await tester.pumpAndSettle();
    expect(backend.initializationCount, 0);
    await tester.tap(find.byTooltip('Go to Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Connection'));
    await tester.pumpAndSettle();
    expect(backend.callbacks, contains('input-1'));
    expect(find.text('Disconnect'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: !kIsWeb);
}

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/special/web_midi_player.dart';
import 'package:flutter_midi_engine/flutter_midi_engine.dart';

class FakeEngine extends FlutterMidiEnginePlatform {
  bool loadSucceeds = true;
  final calls = <String>[];

  @override
  Future<bool> loadSoundfontBytes(Uint8List bytes) async {
    calls.add('load');
    return loadSucceeds;
  }

  @override
  Future<void> stopAllNotes() async => calls.add('stopAll');

  @override
  Future<void> sendControlChange({
    required int controller,
    required int value,
    int channel = 0,
  }) async {
    calls.add('cc:$channel:$controller:$value');
  }

  @override
  Future<void> changeProgram({required int program, int channel = 0}) async {
    calls.add('program:$channel:$program');
  }

  @override
  Future<void> playNote({
    required int note,
    int velocity = 64,
    int channel = 0,
  }) async {
    calls.add('on:$channel:$note:$velocity');
  }

  @override
  Future<void> stopNote({
    required int note,
    int velocity = 64,
    int channel = 0,
  }) async {
    calls.add('off:$channel:$note');
  }
}

void main() {
  testWidgets('loads soundfont and routes instrument and note messages', (
    tester,
  ) async {
    final previous = FlutterMidiEnginePlatform.instance;
    final engine = FakeEngine();
    FlutterMidiEnginePlatform.instance = engine;
    addTearDown(() => FlutterMidiEnginePlatform.instance = previous);
    tester.binding.defaultBinaryMessenger.setMockMessageHandler(
      'flutter/assets',
      (_) async => ByteData(1),
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMessageHandler(
        'flutter/assets',
        null,
      ),
    );

    final player = WebMidiPlayer();
    final id = await player.loadSoundfont(
      path: 'test.sf2',
      bank: 1,
      program: 123,
    );
    await player.playNote(key: 60, velocity: 100, sfId: id);
    await player.stopNote(key: 60, sfId: id);
    await player.selectInstrument(sfId: id, bank: 120, program: 0);
    await player.playNote(key: 36, velocity: 127, sfId: id);

    expect(engine.calls, [
      'load',
      'stopAll',
      'cc:0:0:1',
      'cc:0:32:0',
      'program:0:123',
      'on:0:60:100',
      'off:0:60',
      'stopAll',
      'cc:9:0:0',
      'cc:9:32:0',
      'program:9:0',
      'on:9:36:127',
    ]);

    engine.loadSucceeds = false;
    await expectLater(
      player.loadSoundfont(path: 'test.sf2', bank: 0, program: 0),
      throwsStateError,
    );
  }, skip: !kIsWeb);
}

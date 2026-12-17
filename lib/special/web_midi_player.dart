import 'package:flutter_midi_engine/flutter_midi_engine.dart';
import 'package:flutter_midi_pro/flutter_midi_pro.dart';

class WebMidiPlayer extends MidiPro {
  final FlutterMidiEngine _engine = FlutterMidiEngine();
  int _channel = 0;

  @override
  Future<int> loadSoundfont({
    required String path,
    required int bank,
    required int program,
  }) async {
    if (!await _engine.loadSoundfontFromAsset(path)) {
      throw StateError('Could not load the web soundfont: $path');
    }
    // The web engine has a single soundfont, represented by ID 1.
    await selectInstrument(sfId: 1, bank: bank, program: program);
    return 1;
  }

  @override
  Future<void> selectInstrument({
    required int sfId,
    required int program,
    int channel = 0,
    int bank = 0,
  }) async {
    await _engine.stopAllNotes();
    _channel = bank == 120 ? 9 : channel;
    await _engine.sendControlChange(
      controller: 0,
      value: bank == 120 ? 0 : bank,
      channel: _channel,
    );
    await _engine.sendControlChange(
      controller: 32,
      value: 0,
      channel: _channel,
    );
    await _engine.changeProgram(program: program, channel: _channel);
  }

  @override
  Future<void> playNote({
    int channel = 0,
    required int key,
    required int velocity,
    required int sfId,
  }) => _engine.playNote(note: key, velocity: velocity, channel: _channel);

  @override
  Future<void> stopNote({
    int channel = 0,
    required int key,
    required int sfId,
  }) => _engine.stopNote(note: key, channel: _channel);

  @override
  Future<void> dispose() async {
    await _engine.unloadSoundfont();
  }
}

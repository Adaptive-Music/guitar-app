import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_application_1/page/settings_page.dart';
import 'package:flutter_application_1/song_text.dart';
import 'package:flutter_application_1/widgets/song_text_display.dart';
import 'package:flutter_application_1/widgets/chord.dart';
import 'package:flutter_application_1/widgets/guitar_strings.dart';
import 'package:flutter_application_1/widgets/styled_text.dart';
import 'package:flutter_midi_command/flutter_midi_command.dart';
import 'package:flutter_midi_command_ble/flutter_midi_command_ble.dart';
import 'package:flutter_midi_pro/flutter_midi_pro.dart';
import 'package:flutter_application_1/special/enums.dart';
import 'package:flutter_application_1/special/web_midi_player.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:audio_session/audio_session.dart';


const String appName = "GuitarApp";

// Configuration classes to group related parameters
class ChordState {
  final Chord currentChord;
  final int currentChordIndex;
  final List<Chord> chordList;
  final String songName;
  final String progressionName;
  final List<String> progressionNames;
  final SongText? songText;

  const ChordState({
    required this.currentChord,
    required this.currentChordIndex,
    required this.chordList,
    required this.songName,
    required this.progressionName,
    required this.progressionNames,
    this.songText,
  });
}

class ChordCallbacks {
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final Function(int) onSelect;
  final VoidCallback onUpdate;
  final Function(String) onSelectProgression;

  const ChordCallbacks({
    required this.onNext,
    required this.onPrevious,
    required this.onSelect,
    required this.onUpdate,
    required this.onSelectProgression,
  });
}

class MidiConfig {
  final SharedPreferences? prefs;
  final int? sfID;
  final List<MidiDevice> selectedDevices;
  final GlobalKey<GuitarStringsState> guitarStringsKey;
  final MidiPro midiPlayer;
  final int velocityBoost;
  final int transposition;
  final MidiCommand midiCommand;
  final bool instrumentEnabled;
  final MidiDevice? virtualOutputDevice;
  final Future<void> Function() onMidiAccessGranted;

  const MidiConfig({
    required this.prefs,
    required this.sfID,
    required this.selectedDevices,
    required this.guitarStringsKey,
    required this.midiPlayer,
    required this.velocityBoost,
    required this.transposition,
    required this.midiCommand,
    required this.instrumentEnabled,
    required this.virtualOutputDevice,
    required this.onMidiAccessGranted,
  });
}

class KeyboardControls {
  final String? nextChordKey;
  final bool nextChordLongPress;
  final String? prevChordKey;
  final bool prevChordLongPress;
  final String? nextProgressionKey;
  final bool nextProgressionLongPress;
  final String? prevProgressionKey;
  final bool prevProgressionLongPress;
  final int longPressDuration;

  const KeyboardControls({
    required this.nextChordKey,
    required this.nextChordLongPress,
    required this.prevChordKey,
    required this.prevChordLongPress,
    required this.nextProgressionKey,
    required this.nextProgressionLongPress,
    required this.prevProgressionKey,
    required this.prevProgressionLongPress,
    required this.longPressDuration,
  });
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Force Portrait Mode
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  // Configure audio session for background playback on iOS
  if (!kIsWeb && Platform.isIOS) {
    final session = await AudioSession.instance;
    await session.configure(AudioSessionConfiguration(
      avAudioSessionCategory: AVAudioSessionCategory.playback,
      avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.mixWithOthers,
      avAudioSessionMode: AVAudioSessionMode.defaultMode,
      avAudioSessionRouteSharingPolicy: AVAudioSessionRouteSharingPolicy.defaultPolicy,
      avAudioSessionSetActiveOptions: AVAudioSessionSetActiveOptions.none,
      androidAudioAttributes: const AndroidAudioAttributes(
        contentType: AndroidAudioContentType.music,
        usage: AndroidAudioUsage.media,
      ),
      androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
      androidWillPauseWhenDucked: false,
    ));
    await session.setActive(true);
  }

  runApp(MyApp());
}

class MyApp extends StatefulWidget {
  final MidiPro? midiPlayer;

  const MyApp({super.key, this.midiPlayer});

  @override
  _MyAppState createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  late final MidiPro _midi =
      widget.midiPlayer ?? (kIsWeb ? WebMidiPlayer() : MidiPro());
  final MidiCommand _midi_cmd = MidiCommand();
  int? sfID;
  final GlobalKey<GuitarStringsState> _guitarStringsKey =
      GlobalKey<GuitarStringsState>();

  SharedPreferences? _prefs;
  Instrument selectedInstrument = Instrument.values[0]; // Default value
  bool instrumentEnabled = true;
  int currentChord = 0;
  List<Chord> chords = [];
  String currentProgressionName = '';
  String currentSongName = '';
  List<String> progressionNames = [];
  SongText? songText;
  int velocityBoost = 0;
  int transposition = 0;
  List<String> selectedMidiDeviceNames = [];

  // Keyboard control settings
  String? nextChordKey = 'Space';
  bool nextChordLongPress = false;
  String? prevChordKey = null;
  bool prevChordLongPress = false;
  String? nextProgressionKey = 'Enter';
  bool nextProgressionLongPress = false;
  String? prevProgressionKey = null;
  bool prevProgressionLongPress = true;
  int longPressDuration = 500;

  bool _sfLoading = true;
  bool _midiConnecting = false;
  bool _midiRefreshPending = false;
  bool _webMidiEnabled = false;
  bool _prefLoading = true;
  String? _webAudioError;
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<MidiPacket>? _midiPacketSubscription;
  StreamSubscription<MidiSetupChange>? _midiSetupSubscription;

  List<MidiDevice> selectedMidiDevices = [];
  MidiDevice? virtualOutputDevice;

  Future<void> loadSoundFont() async {
    if (_prefs == null) return; // Don't load if prefs aren't ready

    String? instrumentName = _prefs?.getString('instrument');
    selectedInstrument = instrumentName != null
        ? Instrument.values.firstWhere(
            (e) => e.name == instrumentName,
            orElse: () => Instrument.values[0],
          )
        : Instrument.values[0];

    sfID = await _midi.loadSoundfont(
      path: 'assets/soundfonts/GeneralUserGS.sf2',
      bank: selectedInstrument.bank,
      program: selectedInstrument.program,
    );

    if (!mounted) return;
    setState(() {
      _sfLoading = false;
    });
  }

  Future<void> connectMidiDevice() async {
    if (!mounted || (kIsWeb && !_webMidiEnabled)) return;
    if (_midiConnecting) {
      _midiRefreshPending = true;
      return;
    }
    _midiConnecting = true;
    try {
      do {
        _midiRefreshPending = false;
        selectedMidiDeviceNames =
            _prefs?.getStringList('selectedMidiDevices') ?? [];
        final devices = await _midi_cmd.devices ?? [];
        final connected = <MidiDevice>[];
        for (final device in devices) {
          if (!selectedMidiDeviceNames.contains(device.name)) continue;
          if (!device.connected) await _midi_cmd.connectToDevice(device);
          connected.add(device);
        }
        if (!mounted) return;
        setState(() => selectedMidiDevices = connected);
      } while (_midiRefreshPending && mounted);
    } catch (error, stack) {
      debugPrint('MIDI connection failed: $error\n$stack');
      _messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text('MIDI connection failed: $error')),
      );
    } finally {
      _midiConnecting = false;
    }
  }

  void _listenForMidiSetupChanges() {
    _midiSetupSubscription ??= _midi_cmd.onMidiSetupChanged?.listen((_) {
      unawaited(connectMidiDevice());
    }, onError: (Object error, StackTrace stack) {
      debugPrint('MIDI setup monitoring failed: $error\n$stack');
      _messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text('MIDI setup monitoring failed: $error')),
      );
    });
  }

  Future<void> _enableWebMidi() async {
    if (mounted && kIsWeb && !_webMidiEnabled) {
      _webMidiEnabled = true;
      _listenForMidiSetupChanges();
      await connectMidiDevice();
    }
  }

  void initMidiListening() {
    _midiPacketSubscription =
        _midi_cmd.onMidiPacketReceived?.listen((MidiPacket packet) {
      // packet.data is a Uint8List containing raw MIDI bytes
      Uint8List data = packet.data;
      print('MIDI Data Received: $data');

      // Example: interpret a Note On (0x90) message
      if (data.length >= 3) {
        int status = data[0];
        int note = data[1];
        int velocity = data[2];

        print(
            "Received MIDI message: status=$status, note=$note, velocity=$velocity");
        // Apply velocity boost1
        if (velocity > 0) {
          velocity =
              (velocity + (127 * velocityBoost / 10).round()).clamp(0, 127);
          print("After velocity boost: velocity=$velocity");
        }

        // Determine which string based on note number
        int stringNumber = getStringNumberFromNote(note);
        print("String Number: $stringNumber");

        // Illuminate the corresponding guitar string on Note On
        if ((status & 0xF0) == 0x90 && velocity > 0) {
          // Note On
          _guitarStringsKey.currentState
              ?.playStringNote(stringNumber, velocity);
        } else if ((status & 0xF0) == 0x80 ||
            ((status & 0xF0) == 0x90 && velocity == 0)) {
          // Note Off (either explicit 0x80 or Note On with velocity 0)
          _guitarStringsKey.currentState?.stopStringNote(stringNumber);
        }
      }
    }, onError: (Object error, StackTrace stack) {
      debugPrint('MIDI input failed: $error\n$stack');
      _messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text('MIDI input failed: $error')),
      );
    });
  }

  int getStringNumberFromNote(int note) {
    // Should work with standard or Open C tuning
    // Standard EADGBE: E2(40), A2(45), D3(50), G3(55), B3(59), E4(64)
    // Open C: C2(36), G2(43), C3(48), G3(55), C4(60), E4(64)
    if (note < 42)
      return 0;
    else if (note < 47)
      return 1;
    else if (note < 53)
      return 2;
    else if (note < 58)
      return 3;
    else if (note < 63)
      return 4;
    else
      return 5;
  }

  Future<void> _initPrefs() async {
    _prefs = await SharedPreferences.getInstance();
    await _checkPrefs();
    if (!mounted) return;
    if (!kIsWeb) {
      _midi_cmd.configureBleTransport(UniversalBleMidiTransport());
    }
    initMidiListening();
    if (kIsWeb) {
      try {
        await loadSoundFont();
      } catch (error, stack) {
        FlutterError.reportError(FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'web audio',
        ));
        _webAudioError = 'Could not load audio: $error';
      }
      if (!mounted) return;
      setState(() {
        _sfLoading = false;
        _prefLoading = false;
      });
      return;
    }
    await loadSoundFont(); // Move soundfont loading here
    if (!mounted) return;
    if (Platform.isIOS || Platform.isMacOS) {
      try {
        const inputName = '$appName Input';
        const outputName = '$appName Output';
        await _midi_cmd.addVirtualDevice(name: inputName);
        await _midi_cmd.addVirtualDevice(name: outputName);
        final devices = await _midi_cmd.devices;
        if (devices != null) {
          for (final device in devices) {
            if (device.name == inputName || device.name == outputName) {
              if (!device.connected) await _midi_cmd.connectToDevice(device);
              if (device.name == outputName) virtualOutputDevice = device;
            }
          }
        }
      } catch (error, stack) {
        debugPrint('Virtual MIDI setup failed: $error\n$stack');
        _messengerKey.currentState?.showSnackBar(
          SnackBar(content: Text('Virtual MIDI setup failed: $error')),
        );
      }
    }

    await connectMidiDevice();
    _listenForMidiSetupChanges();
    if (!mounted) return;
    setState(() {
      _prefLoading = false;
      print('Pref loaded');
    });
  }

  _checkPrefs() async {
    if (_prefs?.getString('keyHarmony') == null) {
      await _prefs?.setString('keyHarmony', 'C');
    }

    if (_prefs?.getString('currentScale') == null) {
      _prefs?.setString('currentScale', 'Major');
    }

    if (_prefs?.getString('octave') == null) {
      _prefs?.setString('octave', '4');
    }

    if (_prefs?.getString('instrument') == null) {
      _prefs?.setString('instrument', Instrument.values[0].name);
    }

    if (_prefs?.getString('playingMode') == null) {
      _prefs?.setString('playingMode', 'Single Note');
    }

    if (_prefs?.getInt('velocityBoost') == null) {
      _prefs?.setInt('velocityBoost', 0);
    }

    if (_prefs?.getBool('instrumentEnabled') == null) {
      _prefs?.setBool('instrumentEnabled', true);
    }

    // Migrate old single device preference to new list format
    if (_prefs?.getStringList('selectedMidiDevices') == null) {
      final oldDevice = _prefs?.getString('selectedMidiDevice');
      if (oldDevice != null && oldDevice.isNotEmpty) {
        // Migrate old single device to new list format
        await _prefs?.setStringList('selectedMidiDevices', [oldDevice]);
        print('Migrated old device preference: $oldDevice');
      } else {
        await _prefs?.setStringList('selectedMidiDevices', []);
      }
    }

    // Initialize default chords if not set
    if (_prefs?.getStringList('chords') == null) {
      final defaultChords = [
        'C:major',
        'G:major',
        'A:minor',
        'F:major',
      ];
      await _prefs?.setStringList('chords', defaultChords);
    }

    // Load chords from preferences
    _loadChords();

    // Load velocity boost
    velocityBoost = _prefs?.getInt('velocityBoost') ?? 0;

    // Load instrument enabled
    instrumentEnabled = _prefs?.getBool('instrumentEnabled') ?? true;

    // Load selected MIDI device names
    selectedMidiDeviceNames = _prefs?.getStringList('selectedMidiDevices') ?? [];

    // Load keyboard control settings with proper defaults
    nextChordKey = _prefs?.getString('nextChordKey') ?? 'Space';
    nextChordLongPress = _prefs?.getBool('nextChordLongPress') ?? false;
    prevChordKey = _prefs?.getString('prevChordKey'); // No default, stays null
    prevChordLongPress = _prefs?.getBool('prevChordLongPress') ?? false;
    nextProgressionKey = _prefs?.getString('nextProgressionKey') ?? 'Enter';
    nextProgressionLongPress =
        _prefs?.getBool('nextProgressionLongPress') ?? false;
    prevProgressionKey = _prefs?.getString('prevProgressionKey'); // No default, stays null
    prevProgressionLongPress =
        _prefs?.getBool('prevProgressionLongPress') ?? false;
    longPressDuration = _prefs?.getInt('longPressDuration') ?? 500;

    // if (_prefs?.getString('visuals') == null) {
    //   _prefs?.setString('visuals', 'Grid');
    // }

    //  if (_prefs?.getString('symbols') == null) {
    //   _prefs?.setString('symbols', 'Shapes');
    // }

    // print("Key Harmony: ${_prefs?.getString('keyHarmony')}");
    // print("Octave: ${_prefs?.getString('octave')}");
    // print("Scale: ${_prefs?.getString('currentScale')}");
    // print("Instrument: ${_prefs?.getString('instrument')}");
    // print("Playing Mode: ${_prefs?.getString('playingMode')}");
    // print("Visual: ${_prefs?.getString('visuals')}");
    // print("Symbols: ${_prefs?.getString('symbols')}");

    // print('checkPrefs called');
  }

  void _loadChords() {
    // Load from the new songs system
    currentSongName = _prefs?.getString('currentSongName') ?? 'Default Song';
    currentProgressionName =
        _prefs?.getString('currentProgressionName') ?? 'Default';
    transposition = 0;
    songText = null;

    final songsJson = _prefs?.getString('savedSongs');

    List<Map<String, String>> chordMaps = [];
    progressionNames = [];

    if (songsJson != null) {
      final decoded = json.decode(songsJson) as Map<String, dynamic>;
      if (decoded.containsKey(currentSongName)) {
        final song = decoded[currentSongName] as Map<String, dynamic>;
        final text = song['songText'] as String?;
        if (text != null) songText = SongText.parse(text);
        transposition = (song['transposition'] as int?) ?? 0;
        final progressions = song['progressions'] as Map<String, dynamic>;
        progressionNames = List<String>.from(song['order'] as List);
        if (progressions.containsKey(currentProgressionName)) {
          final progression = progressions[currentProgressionName] as List;
          chordMaps = progression.map((chord) {
            return {
              'key': chord['key'] as String,
              'type': chord['type'] as String,
            };
          }).toList();
        }
      }
    } else {
      // Fallback to old progression system
      final progressionsJson = _prefs?.getString('savedProgressions');
      if (progressionsJson != null) {
        final decoded = json.decode(progressionsJson) as Map<String, dynamic>;
        progressionNames = decoded.keys.toList();
        if (decoded.containsKey(currentProgressionName)) {
          final progression = decoded[currentProgressionName] as List;
          chordMaps = progression.map((chord) {
            return {
              'key': chord['key'] as String,
              'type': chord['type'] as String,
            };
          }).toList();
        }
      }
    }

    // Fallback to old 'chords' key for backwards compatibility (only if no progressions found)
    if (chordMaps.isEmpty) {
      final chordStrings = _prefs?.getStringList('chords') ?? [];
      chordMaps = chordStrings.map((chordStr) {
        final parts = chordStr.split(':');
        return {
          'key': parts.length > 0 ? parts[0] : 'C',
          'type': parts.length > 1 ? parts[1] : 'major',
        };
      }).toList();
      if (chordMaps.isNotEmpty) progressionNames = ['Default'];
    }

    // Convert to Chord objects
    chords = chordMaps.map((chordMap) {
      final keyCenter = KeyCenter.values.firstWhere(
        (k) => k.name == chordMap['key'],
        orElse: () => KeyCenter.cNat,
      );
      final chordType = ChordType.values.firstWhere(
        (t) => t.name == chordMap['type'],
        orElse: () => ChordType.major,
      );

      return Chord(keyCenter, chordType);
    }).toList();

    print(
        'Loaded ${chords.length} chords from progression: $currentProgressionName');
    print('Song has ${progressionNames.length} progressions');
  }

  void _loadProgression(String progressionName) {
    print('_loadProgression called with: $progressionName');
    setState(() {
      _stopCurrentChordNotesAndStrings();
      currentProgressionName = progressionName;

      // Save the selected progression
      _prefs?.setString('currentProgressionName', progressionName);

      // Load chords for this progression
      // Try new format first (savedSongs)
      final songsJson = _prefs?.getString('savedSongs');
      if (songsJson != null) {
        final decoded = json.decode(songsJson) as Map<String, dynamic>;
        if (decoded.containsKey(currentSongName)) {
          final song = decoded[currentSongName] as Map<String, dynamic>;
          final progressions = song['progressions'] as Map<String, dynamic>;
          if (progressions.containsKey(progressionName)) {
            final progression = progressions[progressionName] as List;
            final chordMaps = progression.map((chord) {
              return {
                'key': chord['key'] as String,
                'type': chord['type'] as String,
              };
            }).toList();

            // Convert to Chord objects
            chords = chordMaps.map((chordMap) {
              final keyCenter = KeyCenter.values.firstWhere(
                (k) => k.name == chordMap['key'],
                orElse: () => KeyCenter.cNat,
              );
              final chordType = ChordType.values.firstWhere(
                (t) => t.name == chordMap['type'],
                orElse: () => ChordType.major,
              );

              return Chord(keyCenter, chordType);
            }).toList();

            // Reset to first chord
            currentChord = 0;

            print(
                'Switched to progression: $progressionName with ${chords.length} chords');
            return;
          }
        }
      }

      // Fall back to old format (savedProgressions)
      final progressionsJson = _prefs?.getString('savedProgressions');
      if (progressionsJson != null) {
        final decoded = json.decode(progressionsJson) as Map<String, dynamic>;
        if (decoded.containsKey(progressionName)) {
          final progression = decoded[progressionName] as List;
          final chordMaps = progression.map((chord) {
            return {
              'key': chord['key'] as String,
              'type': chord['type'] as String,
            };
          }).toList();

          // Convert to Chord objects
          chords = chordMaps.map((chordMap) {
            final keyCenter = KeyCenter.values.firstWhere(
              (k) => k.name == chordMap['key'],
              orElse: () => KeyCenter.cNat,
            );
            final chordType = ChordType.values.firstWhere(
              (t) => t.name == chordMap['type'],
              orElse: () => ChordType.major,
            );

            return Chord(keyCenter, chordType);
          }).toList();

          // Reset to first chord
          currentChord = 0;

          print(
              'Switched to progression (old format): $progressionName with ${chords.length} chords');
        }
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initPrefs(); // Only call _initPrefs, which will handle loadSoundFont

    // Enable wakelock to prevent screen timeout
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      WakelockPlus.enable();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    
    if (!kIsWeb && Platform.isIOS) {
      switch (state) {
        case AppLifecycleState.paused:
          // App is in background - maintain audio session
          print('App paused - maintaining background audio');
          break;
        case AppLifecycleState.resumed:
          // App returned to foreground
          print('App resumed');
          // Reconnect MIDI if needed
          connectMidiDevice();
          break;
        case AppLifecycleState.inactive:
          // App is transitioning
          break;
        case AppLifecycleState.detached:
          // App is about to be terminated
          break;
        case AppLifecycleState.hidden:
          // App is hidden
          break;
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midiPacketSubscription?.cancel();
    _midiSetupSubscription?.cancel();
    if (kIsWeb) _midi.dispose();
    // Disable wakelock when the app is closed
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      WakelockPlus.disable();
    }
    super.dispose();
  }

  void _stopCurrentChordNotesAndStrings() {
    if (chords.isNotEmpty && currentChord < chords.length) {
      for (int i = 0; i < chords[currentChord].notes.length; i++) {
        _guitarStringsKey.currentState?.stopStringNote(i);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GuitarApp',
      scaffoldMessengerKey: _messengerKey,
      debugShowCheckedModeBanner: false, // Removes the debug banner
      home: Builder(
        builder: (context) {
          if (_webAudioError != null) {
            return Scaffold(
              body: Center(child: Text(_webAudioError!)),
            );
          }
          if (_sfLoading || _prefLoading) {
            // Show a loading screen while waiting for async task to complete
            return const Scaffold(
              body: Center(child: Text('Loading...')),
            );
          }
          return HomeScreen(
            chordState: ChordState(
              currentChord: chords.isNotEmpty
                  ? chords[currentChord]
                  : Chord(KeyCenter.cNat, ChordType.major),
              currentChordIndex: currentChord,
              chordList: chords,
              songName: currentSongName,
              progressionName: currentProgressionName,
              progressionNames: progressionNames,
              songText: songText,
            ),
            callbacks: ChordCallbacks(
              onNext: () {
                setState(() {
                  _stopCurrentChordNotesAndStrings();
                  if (chords.isNotEmpty) {
                    currentChord = (currentChord + 1) % chords.length;
                  }
                });
              },
              onPrevious: () {
                setState(() {
                  _stopCurrentChordNotesAndStrings();
                  if (chords.isNotEmpty) {
                    currentChord =
                        (currentChord - 1 + chords.length) % chords.length;
                  }
                });
              },
              onSelect: (int index) {
                setState(() {
                  _stopCurrentChordNotesAndStrings();
                  currentChord = index;
                });
              },
              onUpdate: () {
                setState(() {
                  _loadChords();
                  // Reload velocity boost from preferences
                  velocityBoost = _prefs?.getInt('velocityBoost') ?? 0;
                  // Reload instrument enabled from preferences
                  instrumentEnabled = _prefs?.getBool('instrumentEnabled') ?? true;
                  // Reload selected MIDI device names
                  selectedMidiDeviceNames = _prefs?.getStringList('selectedMidiDevices') ?? [];
                  // Clear selectedMidiDevices if no device names are saved
                  if (selectedMidiDeviceNames.isEmpty) {
                    selectedMidiDevices.clear();
                  }
                  // Reload keyboard control settings
                  nextChordKey = _prefs?.getString('nextChordKey');
                  nextChordLongPress =
                      _prefs?.getBool('nextChordLongPress') ?? false;
                  prevChordKey = _prefs?.getString('prevChordKey');
                  prevChordLongPress =
                      _prefs?.getBool('prevChordLongPress') ?? false;
                  nextProgressionKey = _prefs?.getString('nextProgressionKey');
                  nextProgressionLongPress =
                      _prefs?.getBool('nextProgressionLongPress') ?? true;
                  prevProgressionKey = _prefs?.getString('prevProgressionKey');
                  prevProgressionLongPress =
                      _prefs?.getBool('prevProgressionLongPress') ?? true;
                  longPressDuration =
                      _prefs?.getInt('longPressDuration') ?? 500;
                  // Reset to first chord when returning from settings
                  currentChord = 0;
                });
                // Reconnect to MIDI device if device name changed
                connectMidiDevice();
              },
              onSelectProgression: (String progressionName) {
                _loadProgression(progressionName);
              },
            ),
            midiConfig: MidiConfig(
              prefs: _prefs,
              sfID: sfID,
              selectedDevices: selectedMidiDevices,
              guitarStringsKey: _guitarStringsKey,
              midiPlayer: _midi,
              velocityBoost: velocityBoost,
              transposition: transposition,
              midiCommand: _midi_cmd,
              instrumentEnabled: instrumentEnabled,
              virtualOutputDevice: virtualOutputDevice,
              onMidiAccessGranted: _enableWebMidi,
            ),
            keyboardControls: KeyboardControls(
              nextChordKey: nextChordKey,
              nextChordLongPress: nextChordLongPress,
              prevChordKey: prevChordKey,
              prevChordLongPress: prevChordLongPress,
              nextProgressionKey: nextProgressionKey,
              nextProgressionLongPress: nextProgressionLongPress,
              prevProgressionKey: prevProgressionKey,
              prevProgressionLongPress: prevProgressionLongPress,
              longPressDuration: longPressDuration,
            ),
          );
        },
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  final ChordState chordState;
  final ChordCallbacks callbacks;
  final MidiConfig midiConfig;
  final KeyboardControls keyboardControls;

  const HomeScreen({
    super.key,
    required this.chordState,
    required this.callbacks,
    required this.midiConfig,
    required this.keyboardControls,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ScrollController _scrollController = ScrollController();
  final Map<LogicalKeyboardKey, Timer> _longPressTimers = {};
  final Set<LogicalKeyboardKey> _triggeredKeys = {};

  @override
  void initState() {
    super.initState();

    // Make sure wakelock is still enabled when this screen is shown
    if (!kIsWeb) WakelockPlus.enable();
  }

  @override
  void didUpdateWidget(HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Scroll to current chord when it changes or when progression changes
    if (oldWidget.chordState.currentChordIndex !=
            widget.chordState.currentChordIndex ||
        oldWidget.chordState.progressionName !=
            widget.chordState.progressionName) {
      _scrollToCurrentChord();
    }
  }

  void _scrollToCurrentChord() {
    if (_scrollController.hasClients &&
        widget.chordState.chordList.isNotEmpty) {
      // Use ensureVisible for smoother, less jumpy scrolling
      // This only scrolls if the item is not already visible
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          final itemHeight = 56.0 + 1.0; // ListTile height + Divider height
          final targetOffset = widget.chordState.currentChordIndex * itemHeight;
          final viewportHeight = _scrollController.position.viewportDimension;
          final currentOffset = _scrollController.offset;

          // Only scroll if the item is outside the visible area
          if (targetOffset < currentOffset ||
              targetOffset > currentOffset + viewportHeight - itemHeight) {
            // Center the item in the viewport
            final centerOffset =
                targetOffset - (viewportHeight / 2) + (itemHeight / 2);
            final clampedOffset = centerOffset.clamp(
              _scrollController.position.minScrollExtent,
              _scrollController.position.maxScrollExtent,
            );

            _scrollController.animateTo(
              clampedOffset,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOut,
            );
          }
        }
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    // Cancel any active timers
    for (var timer in _longPressTimers.values) {
      timer.cancel();
    }
    _longPressTimers.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final titleText = widget.midiConfig.selectedDevices.isEmpty
        ? 'Not connected - ${widget.chordState.songName}'
        : widget.midiConfig.selectedDevices.length == 1
            ? widget.chordState.songName
            : '${widget.midiConfig.selectedDevices.length} devices - ${widget.chordState.songName}';

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text(titleText),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Go to Settings',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (context) => SettingsPage(
                        prefs: widget.midiConfig.prefs,
                        sfID: widget.midiConfig.sfID,
                        midiPlayer: widget.midiConfig.midiPlayer,
                        onMidiAccessGranted:
                            widget.midiConfig.onMidiAccessGranted)),
              ).then((_) {
                widget.callbacks.onUpdate();
              });
            },
          ),
        ],
      ),
      body: Focus(
        autofocus: true,
        onKeyEvent: (FocusNode node, KeyEvent event) {
          final keyLabel = _getKeyLabel(event.logicalKey);

          if (event is KeyDownEvent) {
            // Skip if this key already triggered an action
            if (_triggeredKeys.contains(event.logicalKey)) {
              return KeyEventResult.handled;
            }

            // Check if this key has a SHORT press action configured
            bool hasShortPressAction = false;
            if ((widget.keyboardControls.nextChordKey != null &&
                    keyLabel == widget.keyboardControls.nextChordKey &&
                    !widget.keyboardControls.nextChordLongPress) ||
                (widget.keyboardControls.prevChordKey != null &&
                    keyLabel == widget.keyboardControls.prevChordKey &&
                    !widget.keyboardControls.prevChordLongPress) ||
                (widget.keyboardControls.nextProgressionKey != null &&
                    keyLabel == widget.keyboardControls.nextProgressionKey &&
                    !widget.keyboardControls.nextProgressionLongPress) ||
                (widget.keyboardControls.prevProgressionKey != null &&
                    keyLabel == widget.keyboardControls.prevProgressionKey &&
                    !widget.keyboardControls.prevProgressionLongPress)) {
              hasShortPressAction = true;
            }

            // Check if this key has a LONG press action configured
            bool hasLongPressAction = false;
            if ((widget.keyboardControls.nextChordKey != null &&
                    keyLabel == widget.keyboardControls.nextChordKey &&
                    widget.keyboardControls.nextChordLongPress) ||
                (widget.keyboardControls.prevChordKey != null &&
                    keyLabel == widget.keyboardControls.prevChordKey &&
                    widget.keyboardControls.prevChordLongPress) ||
                (widget.keyboardControls.nextProgressionKey != null &&
                    keyLabel == widget.keyboardControls.nextProgressionKey &&
                    widget.keyboardControls.nextProgressionLongPress) ||
                (widget.keyboardControls.prevProgressionKey != null &&
                    keyLabel == widget.keyboardControls.prevProgressionKey &&
                    widget.keyboardControls.prevProgressionLongPress)) {
              hasLongPressAction = true;
            }

            // If only short press configured, trigger immediately
            if (hasShortPressAction && !hasLongPressAction) {
              _executeAction(keyLabel, false);
              _triggeredKeys.add(event.logicalKey);
              return KeyEventResult.handled;
            }

            // If long press configured, start timer
            if (hasLongPressAction) {
              _longPressTimers[event.logicalKey] = Timer(
                Duration(
                    milliseconds: widget.keyboardControls.longPressDuration),
                () {
                  // Timer expired - trigger long press action
                  _executeAction(keyLabel, true);
                  _triggeredKeys.add(event.logicalKey);
                },
              );
            }

            return KeyEventResult.handled;
          } else if (event is KeyUpEvent) {
            // Cancel timer if key released before long press duration
            final timer = _longPressTimers[event.logicalKey];
            if (timer != null && timer.isActive) {
              timer.cancel();
              _longPressTimers.remove(event.logicalKey);

              // Key was released before long press - trigger short press if configured
              if (!_triggeredKeys.contains(event.logicalKey)) {
                _executeAction(keyLabel, false);
              }
            }

            // Clear triggered flag
            _triggeredKeys.remove(event.logicalKey);
            _longPressTimers.remove(event.logicalKey);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Column(
          children: [
            // Guitar Strings Visualization
            GuitarStrings(
              key: widget.midiConfig.guitarStringsKey,
              currentChord: widget.chordState.currentChord,
              midiPlayer: widget.midiConfig.midiPlayer,
              sfId: widget.midiConfig.sfID,
              midiCommand: widget.midiConfig.midiCommand,
              instrumentEnabled: widget.midiConfig.instrumentEnabled,
              virtualOutputDevice: widget.midiConfig.virtualOutputDevice,
              transposition: widget.midiConfig.transposition,
            ),
            // Keyboard and Chord List
            Expanded(
              child: Row(
                children: [
                  // Big Button
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: GestureDetector(
                        onTap: nextChord,
                        child: SizedBox(
                          width: double.infinity,
                          height: double.infinity,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 500),
                            curve: Curves.easeInOut,
                            decoration: BoxDecoration(
                              color:
                                  widget.chordState.currentChord.rootKey.color,
                              border: Border.all(color: Colors.black, width: 3),
                              borderRadius: BorderRadius.circular(50),
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: Column(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Center(
                                      child: AnimatedSwitcher(
                                        duration: const Duration(milliseconds: 300),
                                        switchInCurve: Curves.easeInOut,
                                        switchOutCurve: Curves.easeInOut,
                                        transitionBuilder: (Widget child,
                                            Animation<double> animation) {
                                          return FadeTransition(
                                            opacity: animation,
                                            child: child,
                                          );
                                        },
                                        child: FittedBox(
                                          key: ValueKey<String>(
                                              '${widget.chordState.currentChord.rootKey.name}-${widget.chordState.currentChord.type.displayName}'),
                                          fit: BoxFit.scaleDown,
                                          child: Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            children: [
                                              OutlinedText(
                                                widget.chordState.currentChord.rootKey.name.split('/')[0],
                                                fontSize: 500,
                                                fontWeight: FontWeight.w600,
                                              ),
                                              OutlinedText(
                                                widget.chordState.currentChord.type.displayName,
                                                fontSize: 90,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (widget.chordState.songText != null)
                                    Expanded(
                                      flex: 2,
                                      child: SongTextDisplay(
                                        song: widget.chordState.songText!,
                                        chordIndex: widget.chordState.currentChordIndex,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Progression List and Chord List
                  SizedBox(
                    width: 230,
                    child: Column(
                      children: [
                        // Progression List (only show if 2+ progressions)
                        if (widget.chordState.progressionNames.length >= 2) ...[
                          Padding(
                            padding: EdgeInsets.fromLTRB(0, 12, 12, 0),
                            child: Container(
                              height:
                                  widget.chordState.progressionNames.length *
                                      49.5, // 56 for ListTile + 1 for divider
                              decoration: BoxDecoration(
                                border:
                                    Border.all(color: Colors.black, width: 3),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(9),
                                child: Container(
                                  color: Colors.grey[200],
                                  child: ListView.separated(
                                    itemCount: widget
                                        .chordState.progressionNames.length,
                                    separatorBuilder: (context, index) =>
                                        Divider(
                                      height: 1,
                                      thickness: 1,
                                      color: Colors.grey[800],
                                    ),
                                    itemBuilder: (context, index) {
                                      final progName = widget
                                          .chordState.progressionNames[index];
                                      final isSelected = progName ==
                                          widget.chordState.progressionName;
                                      return Container(
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                              : Colors.white,
                                        ),
                                        child: Material(
                                          type: MaterialType.transparency,
                                          child: ListTile(
                                            dense: true,
                                            minLeadingWidth: 12,
                                            leading: SizedBox(
                                              width: 12,
                                              child: Center(
                                                child: isSelected
                                                    ? const ArrowIndicator()
                                                    : const SizedBox.shrink(),
                                              ),
                                            ),
                                            title: ListItemTitle(
                                              index: index,
                                              label: progName,
                                              isSelected: isSelected,
                                            ),
                                            onTap: () => widget.callbacks
                                                .onSelectProgression(progName),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 8),
                        ],
                        // Chord List
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                                0,
                                widget.chordState.progressionNames.length >= 2
                                    ? 0
                                    : 12,
                                12,
                                12),
                            child: Container(
                              decoration: BoxDecoration(
                                border:
                                    Border.all(color: Colors.black, width: 3),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                    9), // Slightly smaller to fit inside border
                                child: Container(
                                  color: Colors.white,
                                  child: ListView.separated(
                                    controller: _scrollController,
                                    itemCount:
                                        widget.chordState.chordList.length,
                                    separatorBuilder: (context, index) =>
                                        Divider(
                                      height: 1,
                                      thickness: 1,
                                      color: Colors.grey[800],
                                    ),
                                    itemBuilder: (context, index) {
                                      final chord =
                                          widget.chordState.chordList[index];
                                      final isSelected = index ==
                                          widget.chordState.currentChordIndex;
                                      // Build compact chord label using sharp key name + chord type symbol
                                      final keyLabel =
                                          chord.rootKey.name.contains('/')
                                              ? chord.rootKey.name.split('/')[0]
                                              : chord.rootKey.name;
                                      final chordLabel =
                                          '${keyLabel} ${chord.type.symbol}';
                                      final isLastItem = index ==
                                          widget.chordState.chordList.length -
                                              1;
                                      return Container(
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? chord.rootKey.color
                                              : chord.rootKey.color
                                                  .withOpacity(0.3),
                                          border: isLastItem
                                              ? Border(
                                                  bottom: BorderSide(
                                                    color: Colors.grey[800]!,
                                                    width: 1,
                                                  ),
                                                )
                                              : null,
                                        ),
                                        child: Material(
                                          type: MaterialType.transparency,
                                          child: ListTile(
                                            // Keep horizontal alignment by reserving space for the indicator
                                            minLeadingWidth: 12,
                                            leading: SizedBox(
                                              width: 12,
                                              child: Center(
                                                child: isSelected
                                                    ? const ArrowIndicator()
                                                    : const SizedBox.shrink(),
                                              ),
                                            ),
                                            title: ListItemTitle(
                                              index: index,
                                              label: chordLabel,
                                              isSelected: isSelected,
                                              fontSize: 18,
                                            ),
                                            onTap: () =>
                                                widget.callbacks.onSelect(index),
                                          ),
                                        ),
                                      );
                                    },
                                  ), // Close ListView.separated
                                ), // Close Container (color)
                              ), // Close ClipRRect
                            ), // Close Container (border)
                          ), // Close Padding
                        ), // Close Expanded
                      ], // Close Column children (progression + chord list)
                    ), // Close Column
                  ), // Close SizedBox (width: 230)
                ], // Close Row children (big button + chord list)
              ), // Close Row
            ), // Close Expanded
          ], // Close Column children (guitar strings + expanded row)
        ), // Close Column
      ), // Close Focus
    );
  }

  void _executeAction(String keyLabel, bool isLongPress) {
    // Check which action this key+press combo maps to
    if (widget.keyboardControls.nextChordKey != null &&
        keyLabel == widget.keyboardControls.nextChordKey &&
        isLongPress == widget.keyboardControls.nextChordLongPress) {
      nextChord();
    } else if (widget.keyboardControls.prevChordKey != null &&
        keyLabel == widget.keyboardControls.prevChordKey &&
        isLongPress == widget.keyboardControls.prevChordLongPress) {
      previousChord();
    } else if (widget.keyboardControls.nextProgressionKey != null &&
        keyLabel == widget.keyboardControls.nextProgressionKey &&
        isLongPress == widget.keyboardControls.nextProgressionLongPress) {
      nextProgression();
    } else if (widget.keyboardControls.prevProgressionKey != null &&
        keyLabel == widget.keyboardControls.prevProgressionKey &&
        isLongPress == widget.keyboardControls.prevProgressionLongPress) {
      previousProgression();
    }
  }

  void nextChord() {
    widget.callbacks.onNext();
  }

  void previousChord() {
    widget.callbacks.onPrevious();
  }

  void nextProgression() {
    // Only switch progressions if there are multiple progressions
    if (widget.chordState.progressionNames.length > 1) {
      final currentIndex = widget.chordState.progressionNames
          .indexOf(widget.chordState.progressionName);
      final nextIndex =
          (currentIndex + 1) % widget.chordState.progressionNames.length;
      final nextProgressionName = widget.chordState.progressionNames[nextIndex];
      widget.callbacks.onSelectProgression(nextProgressionName);
    } else {
      previousChord();
    }
  }

  void previousProgression() {
    // Only switch progressions if there are multiple progressions
    if (widget.chordState.progressionNames.length > 1) {
      final currentIndex = widget.chordState.progressionNames
          .indexOf(widget.chordState.progressionName);
      final prevIndex =
          (currentIndex - 1 + widget.chordState.progressionNames.length) %
              widget.chordState.progressionNames.length;
      final prevProgressionName = widget.chordState.progressionNames[prevIndex];
      widget.callbacks.onSelectProgression(prevProgressionName);
    } else {
      previousChord();
    }
  }

  String _getKeyLabel(LogicalKeyboardKey key) {
    // Handle special keys
    if (key == LogicalKeyboardKey.arrowLeft) return 'Arrow Left';
    if (key == LogicalKeyboardKey.arrowRight) return 'Arrow Right';
    if (key == LogicalKeyboardKey.arrowUp) return 'Arrow Up';
    if (key == LogicalKeyboardKey.arrowDown) return 'Arrow Down';
    if (key == LogicalKeyboardKey.space) return 'Space';
    if (key == LogicalKeyboardKey.enter) return 'Enter';
    if (key == LogicalKeyboardKey.numpadEnter) return 'Numpad Enter';
    if (key == LogicalKeyboardKey.tab) return 'Tab';
    if (key == LogicalKeyboardKey.escape) return 'Escape';
    if (key == LogicalKeyboardKey.backspace) return 'Backspace';
    if (key == LogicalKeyboardKey.delete) return 'Delete';
    if (key == LogicalKeyboardKey.home) return 'Home';
    if (key == LogicalKeyboardKey.end) return 'End';
    if (key == LogicalKeyboardKey.pageUp) return 'Page Up';
    if (key == LogicalKeyboardKey.pageDown) return 'Page Down';

    // Handle modifier keys
    if (key == LogicalKeyboardKey.shiftLeft) return 'Shift Left';
    if (key == LogicalKeyboardKey.shiftRight) return 'Shift Right';
    if (key == LogicalKeyboardKey.controlLeft) return 'Control Left';
    if (key == LogicalKeyboardKey.controlRight) return 'Control Right';
    if (key == LogicalKeyboardKey.altLeft) return 'Alt Left';
    if (key == LogicalKeyboardKey.altRight) return 'Alt Right';
    if (key == LogicalKeyboardKey.metaLeft) return 'Meta Left';
    if (key == LogicalKeyboardKey.metaRight) return 'Meta Right';

    // Handle function keys
    if (key.keyLabel.startsWith('F') && key.keyLabel.length <= 3) {
      return key.keyLabel;
    }

    // Handle regular keys
    if (key.keyLabel.length == 1) {
      return key.keyLabel.toUpperCase();
    }

    // Return the key label as is for anything else
    return key.keyLabel;
  }
}

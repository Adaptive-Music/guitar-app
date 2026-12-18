import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_application_1/main.dart';
import 'package:flutter_application_1/song_text.dart';
import 'package:flutter_application_1/special/enums.dart';
import 'package:flutter_application_1/widgets/styled_text.dart';
import 'package:flutter_midi_pro/flutter_midi_pro.dart';
import 'package:flutter_midi_command/flutter_midi_command.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

class SettingsPage extends StatefulWidget {
  final int? sfID;
  final SharedPreferences? prefs;
  final MidiPro midiPlayer;
  final Future<void> Function()? onMidiAccessGranted;

  const SettingsPage({
    super.key,
    required this.prefs,
    required this.sfID,
    required this.midiPlayer,
    this.onMidiAccessGranted,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool prefLoaded = false;
  final MidiCommand _midiCommand = MidiCommand();

  late Instrument selectedInstrument;
  bool instrumentEnabled = true;
  late List<Map<String, String>> chords;
  late Map<String, dynamic>
      savedSongs; // Song name -> {progressions: {progName: [chords]}, order: [progNames]}
  late String currentSongName;
  late String currentProgressionName;
  int? selectedChordIndex;
  int? selectedProgressionIndex;
  int velocityBoost = 0;
  int transposition = 0;
  bool get isTextSong =>
      (savedSongs[currentSongName] as Map<String, dynamic>)['songText'] != null;
  final ScrollController _leftSideScrollController = ScrollController();

  // Keyboard control settings
  String? nextChordKey = 'Space';
  bool nextChordLongPress = false;
  String? prevChordKey = null;
  bool prevChordLongPress = false;
  String? nextProgressionKey = 'Enter';
  bool nextProgressionLongPress = false;
  String? prevProgressionKey = null;
  bool prevProgressionLongPress = true;
  int longPressDuration = 500; // in milliseconds

  @override
  void initState() {
    super.initState();
    _extractSettings();
    // Select first chord by default
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (chords.isNotEmpty && selectedChordIndex == null) {
        setState(() {
          selectedChordIndex = 0;
        });
      }
    });
  }

  @override
  void dispose() {
    _leftSideScrollController.dispose();
    super.dispose();
  }

  void _extractSettings() {
    selectedInstrument = Instrument.values.firstWhere(
      (e) => e.name == widget.prefs!.getString('instrument'),
      orElse: () => Instrument.values[0],
    );
    instrumentEnabled = widget.prefs!.getBool('instrumentEnabled') ?? true;

    // Load current song and progression names
    currentSongName =
        widget.prefs!.getString('currentSongName') ?? 'Default Song';
    currentProgressionName =
        widget.prefs!.getString('currentProgressionName') ?? 'Default';

    // Load saved songs structure
    final songsJson = widget.prefs!.getString('savedSongs');
    if (songsJson != null) {
      savedSongs = json.decode(songsJson) as Map<String, dynamic>;
    } else {
      savedSongs = {};
    }

    // Migration from old progressions-only format
    if (savedSongs.isEmpty) {
      final progressionsJson = widget.prefs!.getString('savedProgressions');
      if (progressionsJson != null) {
        // Migrate old progressions into a default song
        final decoded = json.decode(progressionsJson) as Map<String, dynamic>;
        final progressions = <String, List<Map<String, String>>>{};
        decoded.forEach((key, value) {
          final chordsList = (value as List).map((chord) {
            return {
              'key': chord['key'] as String,
              'type': chord['type'] as String,
            };
          }).toList();
          progressions[key] = chordsList;
        });
        savedSongs['Default Song'] = {
          'progressions': progressions,
          'order': progressions.keys.toList(),
        };
        currentSongName = 'Default Song';
      } else {
        // Check if there's old 'chords' data from before the progression system
        final chordStrings = widget.prefs!.getStringList('chords') ?? [];
        if (chordStrings.isNotEmpty) {
          // Migrate old data to Default progression in Default Song
          final defaultChords = chordStrings.map((chordStr) {
            final parts = chordStr.split(':');
            return {
              'key': parts.length > 0 ? parts[0] : 'C',
              'type': parts.length > 1 ? parts[1] : 'major',
            };
          }).toList();
          savedSongs['Default Song'] = {
            'progressions': {'Default': defaultChords},
            'order': ['Default'],
          };
          widget.prefs!.remove('chords');
        } else {
          // True first launch - create default song with default progression
          savedSongs['Default Song'] = {
            'progressions': {
              'Default': [
                {'key': 'C', 'type': 'major'},
                {'key': 'F', 'type': 'major'},
                {'key': 'G', 'type': 'major'},
                {'key': 'A', 'type': 'minor'},
              ]
            },
            'order': ['Default'],
          };
        }
        currentSongName = 'Default Song';
        currentProgressionName = 'Default';
      }
    }

    // Load current song and progression
    if (!savedSongs.containsKey(currentSongName)) {
      currentSongName = savedSongs.keys.first;
    }

    final currentSong = savedSongs[currentSongName] as Map<String, dynamic>;
    final progressions = currentSong['progressions'] as Map<String, dynamic>;

    if (!progressions.containsKey(currentProgressionName)) {
      currentProgressionName =
          (currentSong['order'] as List<dynamic>).first.toString();
    }

    // Load chords from current progression
    final progressionData = progressions[currentProgressionName] as List;
    chords = progressionData.map((chord) {
      return {
        'key': chord['key'] as String,
        'type': chord['type'] as String,
      };
    }).toList();
    transposition = (currentSong['transposition'] as int?) ?? 0;

    // Set the selected progression index
    final order = (currentSong['order'] as List).cast<String>();
    selectedProgressionIndex = order.indexOf(currentProgressionName);

    // Load velocity boost
    velocityBoost = widget.prefs!.getInt('velocityBoost') ?? 0;

    // Load keyboard control settings with proper defaults
    nextChordKey = widget.prefs!.getString('nextChordKey') ?? 'Space';
    nextChordLongPress = widget.prefs!.getBool('nextChordLongPress') ?? false;
    prevChordKey =
        widget.prefs!.getString('prevChordKey'); // No default, stays null
    prevChordLongPress = widget.prefs!.getBool('prevChordLongPress') ?? false;
    nextProgressionKey =
        widget.prefs!.getString('nextProgressionKey') ?? 'Enter';
    nextProgressionLongPress =
        widget.prefs!.getBool('nextProgressionLongPress') ?? false;
    prevProgressionKey =
        widget.prefs!.getString('prevProgressionKey'); // No default, stays null
    prevProgressionLongPress =
        widget.prefs!.getBool('prevProgressionLongPress') ?? false;
    longPressDuration = widget.prefs!.getInt('longPressDuration') ?? 500;

    print("Instrument: $selectedInstrument");
    print("Current Song: $currentSongName");
    print("Current Progression: $currentProgressionName");
    print("Chords: $chords");

    setState(() {
      prefLoaded = true;
      print('Pref Loaded');
    });
  }

  Future<void> saveSettings() async {
    try {
      // Save current chords back to current progression
      final currentSong = savedSongs[currentSongName] as Map<String, dynamic>;
      final progressions = currentSong['progressions'] as Map<String, dynamic>;
      progressions[currentProgressionName] = chords
          .map((chord) => {
                'key': chord['key']!,
                'type': chord['type']!,
              })
          .toList();
      currentSong['transposition'] = transposition;

      // Convert to JSON
      final songsJson = json.encode(savedSongs);

      await widget.prefs?.setString('instrument', selectedInstrument.name);
      await widget.prefs?.setBool('instrumentEnabled', instrumentEnabled);
      await widget.prefs?.setString('savedSongs', songsJson);
      await widget.prefs?.setString('currentSongName', currentSongName);
      await widget.prefs
          ?.setString('currentProgressionName', currentProgressionName);
      await widget.prefs?.setInt('velocityBoost', velocityBoost);

      // Save keyboard control settings
      if (nextChordKey != null) {
        await widget.prefs?.setString('nextChordKey', nextChordKey!);
      } else {
        await widget.prefs?.remove('nextChordKey');
      }
      await widget.prefs?.setBool('nextChordLongPress', nextChordLongPress);
      if (prevChordKey != null) {
        await widget.prefs?.setString('prevChordKey', prevChordKey!);
      } else {
        await widget.prefs?.remove('prevChordKey');
      }
      await widget.prefs?.setBool('prevChordLongPress', prevChordLongPress);
      if (nextProgressionKey != null) {
        await widget.prefs
            ?.setString('nextProgressionKey', nextProgressionKey!);
      } else {
        await widget.prefs?.remove('nextProgressionKey');
      }
      await widget.prefs
          ?.setBool('nextProgressionLongPress', nextProgressionLongPress);
      if (prevProgressionKey != null) {
        await widget.prefs
            ?.setString('prevProgressionKey', prevProgressionKey!);
      } else {
        await widget.prefs?.remove('prevProgressionKey');
      }
      await widget.prefs
          ?.setBool('prevProgressionLongPress', prevProgressionLongPress);
      await widget.prefs?.setInt('longPressDuration', longPressDuration);

      final sfID = widget.sfID;
      if (sfID != null) {
        await widget.midiPlayer.selectInstrument(
            sfId: sfID,
            bank: selectedInstrument.bank,
            program: selectedInstrument.program);
      }

      print('settings saved successfully');
      print('Saved song: $currentSongName');
      print('Saved progression: $currentProgressionName');
      print('Saved ${chords.length} chords');
    } catch (e) {
      print('Error saving settings: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error saving settings: $e')),
      );
    }
  }

  // Helper methods for accessing current song data
  Map<String, dynamic> get currentSongProgressions {
    final song = savedSongs[currentSongName] as Map<String, dynamic>;
    return song['progressions'] as Map<String, dynamic>;
  }

  List<String> get currentSongProgressionOrder {
    final song = savedSongs[currentSongName] as Map<String, dynamic>;
    return List<String>.from(song['order']);
  }

  void setCurrentSongProgressionOrder(List<String> order) {
    final song = savedSongs[currentSongName] as Map<String, dynamic>;
    song['order'] = order;
  }

  Future<int?> _editSliderValue({
    required String label,
    required int value,
    required int min,
    required int max,
  }) {
    final formKey = GlobalKey<FormState>();
    var input = value.toString();
    return showDialog<int>(
      context: context,
      builder: (dialogContext) {
        void submit() {
          if (formKey.currentState!.validate()) {
            Navigator.pop(dialogContext, int.parse(input.trim()));
          }
        }

        return AlertDialog(
          title: Text('Edit $label'),
          content: Form(
            key: formKey,
            child: TextFormField(
              initialValue: input,
              autofocus: true,
              keyboardType: TextInputType.numberWithOptions(signed: min < 0),
              decoration: InputDecoration(labelText: '$label ($min to $max)'),
              onChanged: (value) => input = value,
              onFieldSubmitted: (_) => submit(),
              validator: (value) {
                final number = int.tryParse(value?.trim() ?? '');
                if (number == null || number < min || number > max) {
                  return 'Enter a whole number from $min to $max';
                }
                return null;
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text('Cancel'),
            ),
            TextButton(
              onPressed: submit,
              child: Text('Apply'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _editTransposition() async {
    final value = await _editSliderValue(
        label: 'Transpose', value: transposition, min: -24, max: 24);
    if (!mounted || value == null) return;
    setState(() {
      transposition = value;
      (savedSongs[currentSongName] as Map<String, dynamic>)['transposition'] =
          value;
    });
  }

  Future<void> _editVelocityBoost() async {
    final value = await _editSliderValue(
        label: 'Volume Boost', value: velocityBoost, min: 0, max: 10);
    if (!mounted || value == null) return;
    setState(() {
      velocityBoost = value;
    });
  }

  void addChord() {
    setState(() {
      chords.add({'key': 'C', 'type': 'major'});
      selectedChordIndex = chords.length - 1; // Select the newly added chord
    });

    // Scroll to bottom to make the new chord visible
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_leftSideScrollController.hasClients) {
        _leftSideScrollController.animateTo(
          _leftSideScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void removeChord(int index) {
    setState(() {
      if (chords.length > 1) {
        chords.removeAt(index);
        // Update selection
        if (selectedChordIndex != null) {
          if (selectedChordIndex == index) {
            selectedChordIndex = index > 0 ? index - 1 : 0;
          } else if (selectedChordIndex! > index) {
            selectedChordIndex = selectedChordIndex! - 1;
          }
        }
      }
    });
  }

  void updateChord(int index, String key, String type) {
    setState(() {
      chords[index] = {'key': key, 'type': type};
    });
  }

  void reorderChords(int oldIndex, int newIndex) {
    setState(() {
      if (newIndex > oldIndex) {
        newIndex -= 1;
      }
      final chord = chords.removeAt(oldIndex);
      chords.insert(newIndex, chord);

      // Update selection to follow the moved chord
      if (selectedChordIndex == oldIndex) {
        selectedChordIndex = newIndex;
      } else if (selectedChordIndex != null) {
        if (oldIndex < selectedChordIndex! && newIndex >= selectedChordIndex!) {
          selectedChordIndex = selectedChordIndex! - 1;
        } else if (oldIndex > selectedChordIndex! &&
            newIndex <= selectedChordIndex!) {
          selectedChordIndex = selectedChordIndex! + 1;
        }
      }
    });
  }

  void loadProgression(String name) {
    print('Loading progression: $name');
    final progressions = currentSongProgressions;
    print('Available progressions: ${progressions.keys}');
    print('Progression chords: ${progressions[name]}');

    setState(() {
      // First, commit any unsaved edits of the CURRENT progression back to savedSongs
      if (progressions.containsKey(currentProgressionName)) {
        progressions[currentProgressionName] = chords
            .map((chord) => {
                  'key': chord['key']!,
                  'type': chord['type']!,
                })
            .toList();
      }

      // Now switch to the requested progression and load its chords
      currentProgressionName = name;
      final progressionData = progressions[name] as List;
      chords = progressionData
          .map((chord) => {
                'key': chord['key'] as String,
                'type': chord['type'] as String,
              })
          .toList();
      selectedChordIndex = chords.isNotEmpty ? 0 : null; // Select first chord
      selectedProgressionIndex = currentSongProgressionOrder.indexOf(name);
    });
    print('Loaded chords: $chords');
  }

  void createNewProgression() async {
    final nameController = TextEditingController(text: 'New Progression');
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('New Progression'),
        content: TextField(
          controller: nameController,
          decoration: InputDecoration(labelText: 'Progression Name'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, nameController.text),
            child: Text('Create'),
          ),
        ],
      ),
    );

    if (result != null &&
        result.isNotEmpty &&
        !currentSongProgressions.containsKey(result)) {
      setState(() {
        // First, commit any unsaved edits of the CURRENT progression back to savedSongs
        final progressions = currentSongProgressions;
        if (progressions.containsKey(currentProgressionName)) {
          progressions[currentProgressionName] = chords
              .map((chord) => {
                    'key': chord['key']!,
                    'type': chord['type']!,
                  })
              .toList();
        }

        // Now create the new progression
        progressions[result] = [
          {'key': 'C', 'type': 'major'}
        ];
        // Add to order list
        final order = currentSongProgressionOrder;
        order.add(result);
        setCurrentSongProgressionOrder(order);
        currentProgressionName = result;
        chords = [
          {'key': 'C', 'type': 'major'}
        ];
        selectedChordIndex = 0;
        selectedProgressionIndex =
            order.indexOf(result); // Use indexOf instead of length - 1
      });
    }
  }

  void renameProgression() async {
    final nameController = TextEditingController(text: currentProgressionName);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Rename Progression'),
        content: TextField(
          controller: nameController,
          decoration: InputDecoration(labelText: 'Progression Name'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, nameController.text),
            child: Text('Rename'),
          ),
        ],
      ),
    );

    if (result != null &&
        result.isNotEmpty &&
        result != currentProgressionName) {
      if (currentSongProgressions.containsKey(result)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('A progression with that name already exists')),
        );
        return;
      }
      setState(() {
        final progressions = currentSongProgressions;
        progressions[result] = progressions[currentProgressionName]!;
        progressions.remove(currentProgressionName);
        // Update order list
        final order = currentSongProgressionOrder;
        final index = order.indexOf(currentProgressionName);
        order[index] = result;
        setCurrentSongProgressionOrder(order);
        currentProgressionName = result;
      });
    }
  }

  void deleteProgression() async {
    final progressions = currentSongProgressions;
    if (progressions.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cannot delete the last progression')),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete Progression'),
        content:
            Text('Are you sure you want to delete "$currentProgressionName"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      setState(() {
        progressions.remove(currentProgressionName);
        // Update order list
        final order = currentSongProgressionOrder;
        order.remove(currentProgressionName);
        setCurrentSongProgressionOrder(order);
        // Load first remaining progression
        currentProgressionName = order.first;
        final progressionData = progressions[currentProgressionName] as List;
        chords = progressionData.map((chord) {
          return {
            'key': chord['key'] as String,
            'type': chord['type'] as String,
          };
        }).toList();
        selectedProgressionIndex = 0;
      });
    }
  }

  void duplicateProgression() async {
    final nameController =
        TextEditingController(text: '$currentProgressionName (Copy)');
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Duplicate Progression'),
        content: TextField(
          controller: nameController,
          decoration: InputDecoration(labelText: 'New Progression Name'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, nameController.text),
            child: Text('Duplicate'),
          ),
        ],
      ),
    );

    if (result != null &&
        result.isNotEmpty &&
        !currentSongProgressions.containsKey(result)) {
      setState(() {
        final progressions = currentSongProgressions;
        progressions[result] =
            List.from(chords.map((chord) => Map<String, String>.from(chord)));
        // Add to order list
        final order = currentSongProgressionOrder;
        order.add(result);
        setCurrentSongProgressionOrder(order);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Created "$result"')),
      );
    }
  }

  void reorderProgressions(int oldIndex, int newIndex) {
    setState(() {
      if (newIndex > oldIndex) {
        newIndex -= 1;
      }
      final order = currentSongProgressionOrder;
      final progression = order.removeAt(oldIndex);
      order.insert(newIndex, progression);
      setCurrentSongProgressionOrder(order);

      // Update selection to follow the moved progression
      if (selectedProgressionIndex == oldIndex) {
        selectedProgressionIndex = newIndex;
      } else if (selectedProgressionIndex != null) {
        if (oldIndex < selectedProgressionIndex! &&
            newIndex >= selectedProgressionIndex!) {
          selectedProgressionIndex = selectedProgressionIndex! - 1;
        } else if (oldIndex > selectedProgressionIndex! &&
            newIndex <= selectedProgressionIndex!) {
          selectedProgressionIndex = selectedProgressionIndex! + 1;
        }
      }
    });
  }

  // Song management methods
  void loadSong(String name) {
    setState(() {
      // Commit current progression's chords for the currently selected song before switching songs
      if (savedSongs.containsKey(currentSongName)) {
        final currentSong = savedSongs[currentSongName] as Map<String, dynamic>;
        final progressions =
            currentSong['progressions'] as Map<String, dynamic>;
        if (progressions.containsKey(currentProgressionName)) {
          progressions[currentProgressionName] = chords
              .map((chord) => {
                    'key': chord['key']!,
                    'type': chord['type']!,
                  })
              .toList();
        }
      }

      // Now switch to the new song
      currentSongName = name;
      final song = savedSongs[name] as Map<String, dynamic>;
      transposition = (song['transposition'] as int?) ?? 0;
      final order = List<String>.from(song['order']);
      currentProgressionName = order.first;

      // Load the first progression's chords directly (don't call loadProgression to avoid double-commit)
      final newSongProgressions = song['progressions'] as Map<String, dynamic>;
      final progressionData =
          newSongProgressions[currentProgressionName] as List;
      chords = progressionData
          .map((chord) => {
                'key': chord['key'] as String,
                'type': chord['type'] as String,
              })
          .toList();
      selectedChordIndex = chords.isNotEmpty ? 0 : null;
      selectedProgressionIndex = 0;
    });
  }

  void createNewSong() async {
    final nameController = TextEditingController(text: 'New Song');
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('New Song'),
        content: TextField(
          controller: nameController,
          decoration: InputDecoration(labelText: 'Song Name'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, nameController.text),
            child: Text('Create'),
          ),
        ],
      ),
    );

    if (result != null &&
        result.isNotEmpty &&
        !savedSongs.containsKey(result)) {
      setState(() {
        // First, commit any unsaved edits of the CURRENT progression for the current song
        if (savedSongs.containsKey(currentSongName)) {
          final currentSong =
              savedSongs[currentSongName] as Map<String, dynamic>;
          final progressions =
              currentSong['progressions'] as Map<String, dynamic>;
          if (progressions.containsKey(currentProgressionName)) {
            progressions[currentProgressionName] = chords
                .map((chord) => {
                      'key': chord['key']!,
                      'type': chord['type']!,
                    })
                .toList();
          }
        }

        // Now create the new song
        savedSongs[result] = {
          'progressions': {
            'Default': [
              {'key': 'C', 'type': 'major'}
            ]
          },
          'order': ['Default'],
          'transposition': 0,
        };
        currentSongName = result;
        currentProgressionName = 'Default';
        transposition = 0;
        chords = [
          {'key': 'C', 'type': 'major'}
        ];
        selectedChordIndex = 0;
        selectedProgressionIndex = 0;
      });
    }
  }

  Future<void> importSongText() async {
    var nameText = '';
    var songText = '';
    String? error;
    final result = await showDialog<(String, SongText)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Import song text'),
          content: SizedBox(
            width: 650,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  onChanged: (value) => nameText = value,
                  decoration: const InputDecoration(labelText: 'Song name'),
                ),
                Flexible(
                  child: TextField(
                    onChanged: (value) => songText = value,
                    minLines: 5,
                    maxLines: 10,
                    style: const TextStyle(fontFamily: songTextFontFamily),
                    decoration: const InputDecoration(
                      labelText: 'Paste chords and lyrics',
                      hintText: '[Verse]\nC       G\nLyrics here',
                    ),
                  ),
                ),
                if (error != null)
                  Text(error!, style: const TextStyle(color: Colors.red)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                final name = nameText.trim();
                if (name.isEmpty || savedSongs.containsKey(name)) {
                  setDialogState(() => error = name.isEmpty
                      ? 'Enter a song name.'
                      : 'A song with that name already exists.');
                  return;
                }
                try {
                  final song = SongText.parse(songText);
                  Navigator.pop(context, (name, song));
                } on FormatException catch (exception) {
                  setDialogState(() => error = exception.message);
                }
              },
              child: const Text('Import'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || result == null) return;
    final (name, song) = result;
    setState(() {
      savedSongs[name] = {
        'progressions': {
          'Default': song.chords
              .map((chord) => {'key': chord.key.name, 'type': chord.type.name})
              .toList(),
        },
        'order': ['Default'],
        'transposition': 0,
        'songText': song.text,
      };
    });
    loadSong(name);
  }

  void renameSong() async {
    final nameController = TextEditingController(text: currentSongName);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Rename Song'),
        content: TextField(
          controller: nameController,
          decoration: InputDecoration(labelText: 'Song Name'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, nameController.text),
            child: Text('Rename'),
          ),
        ],
      ),
    );

    if (result != null && result.isNotEmpty && result != currentSongName) {
      if (savedSongs.containsKey(result)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('A song with that name already exists')),
        );
        return;
      }
      setState(() {
        savedSongs[result] = savedSongs[currentSongName]!;
        savedSongs.remove(currentSongName);
        currentSongName = result;
      });
    }
  }

  void deleteSong() async {
    if (savedSongs.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cannot delete the last song')),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete Song'),
        content: Text('Are you sure you want to delete "$currentSongName"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      setState(() {
        savedSongs.remove(currentSongName);
        loadSong(savedSongs.keys.first);
      });
    }
  }

  void duplicateSong() async {
    final nameController =
        TextEditingController(text: '$currentSongName (Copy)');
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Duplicate Song'),
        content: TextField(
          controller: nameController,
          decoration: InputDecoration(labelText: 'New Song Name'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, nameController.text),
            child: Text('Duplicate'),
          ),
        ],
      ),
    );

    if (result != null &&
        result.isNotEmpty &&
        !savedSongs.containsKey(result)) {
      setState(() {
        // Deep copy the song
        final originalSong =
            savedSongs[currentSongName] as Map<String, dynamic>;
        final originalProgressions =
            originalSong['progressions'] as Map<String, dynamic>;
        final newProgressions = <String, dynamic>{};
        originalProgressions.forEach((key, value) {
          newProgressions[key] = List.from(
              (value as List).map((chord) => Map<String, String>.from(chord)));
        });
        savedSongs[result] = {
          'progressions': newProgressions,
          'order': List<String>.from(originalSong['order']),
          'transposition': (originalSong['transposition'] as int?) ?? 0,
          if (originalSong['songText'] != null)
            'songText': originalSong['songText'],
        };
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Created "$result"')),
      );
    }
  }

  void _showChordTypeInfo() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Chord Types'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: ChordType.values
                  .map(
                    (t) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4.0),
                      child: Row(
                        children: [
                          Container(
                            width: 70,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              t.symbol,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              t.displayName,
                              style: TextStyle(fontSize: 14),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildChordListItem(int index) {
    final chord = chords[index];
    final isSelected = selectedChordIndex == index;
    final keyCenter = KeyCenter.values.firstWhere(
      (k) => k.name == chord['key'],
      orElse: () => KeyCenter.cNat,
    );
    final chordType = ChordType.values.firstWhere(
      (t) => t.name == chord['type'],
      orElse: () => ChordType.major,
    );

    final keyLabel = keyCenter.name.contains('/')
        ? keyCenter.name.split('/')[0]
        : keyCenter.name;
    final chordLabel = '${keyLabel} ${chordType.symbol}';

    return Container(
      key: ValueKey('$index-${chord['key']}-${chord['type']}'),
      decoration: BoxDecoration(
        color: isSelected ? keyCenter.color : keyCenter.color.withOpacity(0.3),
        border: Border(
          bottom: BorderSide(
            color: Colors.grey,
            width: 1,
          ),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          minLeadingWidth: 12,
          leading: SizedBox(
            width: 12,
            child: Center(
              child:
                  isSelected ? const ArrowIndicator() : const SizedBox.shrink(),
            ),
          ),
          title: ListItemTitle(
            index: index,
            label: chordLabel,
            isSelected: isSelected,
            fontSize: 18,
          ),
          trailing: isTextSong ? null : ReorderableDragStartListener(
            index: index,
            child: Icon(Icons.drag_handle),
          ),
          onTap: () {
            setState(() {
              selectedChordIndex = index;
            });
          },
        ),
      ),
    );
  }

  Widget _buildProgressionListItem(int index) {
    final order = currentSongProgressionOrder;
    final progressionName = order[index];
    final isSelected = selectedProgressionIndex == index;

    return Container(
      key: ValueKey('progression-$index-$progressionName'),
      decoration: BoxDecoration(
        color:
            isSelected ? Theme.of(context).colorScheme.primary : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: Colors.grey,
            width: 1,
          ),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          dense: true,
          minLeadingWidth: 12,
          leading: SizedBox(
            width: 12,
            child: Center(
              child:
                  isSelected ? const ArrowIndicator() : const SizedBox.shrink(),
            ),
          ),
          title: ListItemTitle(
            index: index,
            label: progressionName,
            isSelected: isSelected,
          ),
          trailing: isTextSong ? null : ReorderableDragStartListener(
            index: index,
            child: Icon(Icons.drag_handle, size: 20),
          ),
          onTap: () {
            loadProgression(progressionName);
          },
        ),
      ),
    );
  }

  void _showControlsPopup() {
    // Save original values in case user cancels
    final originalNextChordKey = nextChordKey;
    final originalNextChordLongPress = nextChordLongPress;
    final originalPrevChordKey = prevChordKey;
    final originalPrevChordLongPress = prevChordLongPress;
    final originalNextProgressionKey = nextProgressionKey;
    final originalNextProgressionLongPress = nextProgressionLongPress;
    final originalPrevProgressionKey = prevProgressionKey;
    final originalPrevProgressionLongPress = prevProgressionLongPress;
    final originalLongPressDuration = longPressDuration;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          // Check for duplicate key bindings
          Set<String> getDuplicateBindings() {
            final bindings = <String, List<String>>{};
            final duplicates = <String>{};

            void checkBinding(String? key, bool isLongPress, String action) {
              if (key == null) return; // Skip null keys
              final bindingKey = '$key${isLongPress ? ':long' : ':short'}';
              if (!bindings.containsKey(bindingKey)) {
                bindings[bindingKey] = [];
              }
              bindings[bindingKey]!.add(action);
            }

            checkBinding(nextChordKey, nextChordLongPress, 'Next Chord');
            checkBinding(prevChordKey, prevChordLongPress, 'Previous Chord');
            checkBinding(nextProgressionKey, nextProgressionLongPress,
                'Next Progression');
            checkBinding(prevProgressionKey, prevProgressionLongPress,
                'Previous Progression');

            // Find which actions have duplicates
            bindings.forEach((key, actions) {
              if (actions.length > 1) {
                duplicates.addAll(actions);
              }
            });

            return duplicates;
          }

          final duplicateActions = getDuplicateBindings();

          return AlertDialog(
            title: Text('Keyboard / Accessibility Switch Controls'),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Long Press Duration',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Slider(
                            value: longPressDuration.toDouble(),
                            min: 100,
                            max: 1000,
                            divisions: 9,
                            label: '${longPressDuration}ms',
                            onChanged: (value) {
                              setDialogState(() {
                                setState(() {
                                  longPressDuration = value.round();
                                });
                              });
                            },
                          ),
                        ),
                        SizedBox(width: 8),
                        SizedBox(
                          width: 60,
                          child: Text(
                            '${longPressDuration}ms',
                            style: TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 16),
                    Divider(),
                    SizedBox(height: 16),
                    _buildKeyBindingControl(
                      'Next Chord',
                      nextChordKey,
                      nextChordLongPress,
                      duplicateActions.contains('Next Chord'),
                      (key) {
                        setDialogState(() {
                          setState(() {
                            nextChordKey = key;
                          });
                        });
                      },
                      (value) {
                        setDialogState(() {
                          setState(() {
                            nextChordLongPress = value;
                          });
                        });
                      },
                    ),
                    SizedBox(height: 16),
                    Divider(),
                    SizedBox(height: 16),
                    _buildKeyBindingControl(
                      'Previous Chord',
                      prevChordKey,
                      prevChordLongPress,
                      duplicateActions.contains('Previous Chord'),
                      (key) {
                        setDialogState(() {
                          setState(() {
                            prevChordKey = key;
                          });
                        });
                      },
                      (value) {
                        setDialogState(() {
                          setState(() {
                            prevChordLongPress = value;
                          });
                        });
                      },
                    ),
                    SizedBox(height: 16),
                    Divider(),
                    SizedBox(height: 16),
                    _buildKeyBindingControl(
                      'Next Progression',
                      nextProgressionKey,
                      nextProgressionLongPress,
                      duplicateActions.contains('Next Progression'),
                      (key) {
                        setDialogState(() {
                          setState(() {
                            nextProgressionKey = key;
                          });
                        });
                      },
                      (value) {
                        setDialogState(() {
                          setState(() {
                            nextProgressionLongPress = value;
                          });
                        });
                      },
                    ),
                    SizedBox(height: 16),
                    Divider(),
                    SizedBox(height: 16),
                    _buildKeyBindingControl(
                      'Previous Progression',
                      prevProgressionKey,
                      prevProgressionLongPress,
                      duplicateActions.contains('Previous Progression'),
                      (key) {
                        setDialogState(() {
                          setState(() {
                            prevProgressionKey = key;
                          });
                        });
                      },
                      (value) {
                        setDialogState(() {
                          setState(() {
                            prevProgressionLongPress = value;
                          });
                        });
                      },
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              IconButton(
                icon: Icon(Icons.close, color: Colors.black),
                onPressed: () {
                  // Restore original values
                  setState(() {
                    nextChordKey = originalNextChordKey;
                    nextChordLongPress = originalNextChordLongPress;
                    prevChordKey = originalPrevChordKey;
                    prevChordLongPress = originalPrevChordLongPress;
                    nextProgressionKey = originalNextProgressionKey;
                    nextProgressionLongPress = originalNextProgressionLongPress;
                    prevProgressionKey = originalPrevProgressionKey;
                    prevProgressionLongPress = originalPrevProgressionLongPress;
                    longPressDuration = originalLongPressDuration;
                  });
                  Navigator.pop(context);
                },
                tooltip: 'Cancel',
              ),
              IconButton(
                icon: Icon(Icons.check,
                    color:
                        duplicateActions.isEmpty ? Colors.black : Colors.grey),
                onPressed: duplicateActions.isEmpty
                    ? () {
                        // No duplicates, close the dialog
                        Navigator.pop(context);
                      }
                    : null,
                tooltip:
                    duplicateActions.isEmpty ? 'Save' : 'Fix duplicates first',
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildKeyBindingControl(
    String label,
    String? currentKey,
    bool isLongPress,
    bool isDuplicate,
    Function(String?) onKeyChanged,
    Function(bool) onLongPressChanged,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 15,
            color: isDuplicate ? Colors.red : Colors.black,
          ),
        ),
        SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: () => _showKeyCapture(label, currentKey, onKeyChanged),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: isDuplicate ? Colors.red : Colors.grey,
                      width: isDuplicate ? 2 : 1,
                    ),
                    borderRadius: BorderRadius.circular(4),
                    color: isDuplicate
                        ? Colors.red[50]
                        : (currentKey == null
                            ? Colors.grey[200]
                            : Colors.grey[100]),
                  ),
                  child: Text(
                    currentKey ?? 'Not Set',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: currentKey == null
                          ? Colors.grey[600]
                          : (isDuplicate ? Colors.red[900] : Colors.black),
                      fontStyle: currentKey == null
                          ? FontStyle.italic
                          : FontStyle.normal,
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(width: 8),
            IconButton(
              icon: Icon(Icons.clear, size: 20),
              onPressed: currentKey != null ? () => onKeyChanged(null) : null,
              tooltip: currentKey != null ? 'Clear binding' : 'No binding set',
              padding: EdgeInsets.zero,
              constraints: BoxConstraints(),
              color: currentKey != null ? Colors.grey[700] : Colors.grey[300],
            ),
            SizedBox(width: 12),
            Text(
              'Long Press:',
              style: TextStyle(
                fontSize: 13,
                color: isDuplicate ? Colors.red : Colors.black,
              ),
            ),
            SizedBox(width: 8),
            Switch(
              value: isLongPress,
              onChanged: onLongPressChanged,
              activeColor: isDuplicate ? Colors.red : null,
              activeTrackColor: isDuplicate ? Colors.red[200] : null,
            ),
          ],
        ),
      ],
    );
  }

  void _showKeyCapture(
      String label, String? currentKey, Function(String?) onKeyChanged) {
    showDialog(
      context: context,
      builder: (context) => KeyCaptureDialog(
        label: label,
        currentKey: currentKey,
        onKeyChanged: onKeyChanged,
      ),
    );
  }

  void _showConnectionPopup() async {
    late final List<MidiDevice> devices;
    try {
      devices = await _midiCommand.devices ?? [];
      await widget.onMidiAccessGranted?.call();
      final refreshed = await _midiCommand.devices ?? [];
      devices
        ..clear()
        ..addAll(refreshed);
    } catch (error) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('MIDI access failed'),
          content: Text(
            'Could not access MIDI devices: $error\n\n'
            'On web, use Chrome or Edge over HTTPS or localhost and allow '
            'MIDI and system-exclusive (SysEx) access.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      return;
    }
    if (!mounted) return;
    // remove virtual devices from the list
    devices.removeWhere((device) => device.name.contains(appName));

    // Get saved device names to show unavailable ones
    final savedDeviceNames =
        widget.prefs?.getStringList('selectedMidiDevices') ?? [];
    final availableDeviceNames = devices.map((d) => d.name).toSet();
    final unavailableDeviceNames = savedDeviceNames
        .where((name) => !availableDeviceNames.contains(name))
        .toList();

    var scanning = false;
    var scanStarting = false;
    await showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: Text('MIDI Input Device Connection'),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Available MIDI Devices',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  SizedBox(height: 16),
                  Container(
                    height: 300,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey, width: 2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: (devices.isEmpty && unavailableDeviceNames.isEmpty)
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.search_off,
                                    size: 48, color: Colors.grey),
                                SizedBox(height: 16),
                                Text(
                                  'No MIDI devices found',
                                  style: TextStyle(color: Colors.grey),
                                ),
                                SizedBox(height: 8),
                                Text(
                                  'Try scanning for devices',
                                  style: TextStyle(
                                      color: Colors.grey, fontSize: 12),
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount:
                                devices.length + unavailableDeviceNames.length,
                            separatorBuilder: (context, index) => Divider(
                              height: 1,
                              thickness: 1,
                              color: Colors.grey[300],
                            ),
                            itemBuilder: (context, index) {
                              // Show available devices first, then unavailable saved devices
                              if (index < devices.length) {
                                final device = devices[index];
                                final isConnected = device.connected;

                                return ListTile(
                                  leading: Icon(
                                    isConnected
                                        ? Icons.check_circle
                                        : Icons.circle_outlined,
                                    color: isConnected
                                        ? Colors.green
                                        : Colors.grey,
                                  ),
                                  title: Text(
                                    device.name,
                                    style: TextStyle(
                                      fontWeight: isConnected
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                    ),
                                  ),
                                  subtitle: Text(
                                    isConnected ? 'Connected' : 'Available',
                                    style: TextStyle(
                                      color: isConnected
                                          ? Colors.green
                                          : Colors.grey,
                                      fontSize: 12,
                                    ),
                                  ),
                                  trailing: isConnected
                                      ? TextButton(
                                          onPressed: () async {
                                            try {
                                              // Remove this device from the selected devices list
                                              final selectedDevices =
                                                  widget.prefs?.getStringList(
                                                          'selectedMidiDevices') ??
                                                      [];
                                              selectedDevices
                                                  .remove(device.name);
                                              await widget.prefs?.setStringList(
                                                  'selectedMidiDevices',
                                                  selectedDevices);

                                              _midiCommand
                                                  .disconnectDevice(device);
                                              // Wait a moment for disconnect to process
                                              await Future.delayed(
                                                  Duration(milliseconds: 300));
                                              // Refresh the device list
                                              final newDevices =
                                                  await _midiCommand.devices ??
                                                      [];
                                              if (!context.mounted) return;
                                              setDialogState(() {
                                                devices.clear();
                                                devices.addAll(newDevices);
                                                devices.removeWhere((device) =>
                                                    device.name
                                                        .contains(appName));
                                              });
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                        'Disconnected from ${device.name}'),
                                                    duration:
                                                        Duration(seconds: 2),
                                                  ),
                                                );
                                              }
                                            } catch (e) {
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                        'Failed to disconnect: $e'),
                                                    duration:
                                                        Duration(seconds: 2),
                                                  ),
                                                );
                                              }
                                            }
                                          },
                                          child: Text('Disconnect'),
                                        )
                                      : TextButton(
                                          onPressed: () async {
                                            try {
                                              await _midiCommand
                                                  .connectToDevice(device);

                                              // Add this device to the selected devices list
                                              final selectedDevices =
                                                  widget.prefs?.getStringList(
                                                          'selectedMidiDevices') ??
                                                      [];
                                              if (!selectedDevices
                                                  .contains(device.name)) {
                                                selectedDevices
                                                    .add(device.name);
                                                await widget.prefs
                                                    ?.setStringList(
                                                        'selectedMidiDevices',
                                                        selectedDevices);
                                              }

                                              // Wait a moment for connection to establish
                                              await Future.delayed(
                                                  Duration(milliseconds: 300));
                                              // Refresh the device list
                                              final newDevices =
                                                  await _midiCommand.devices ??
                                                      [];
                                              if (!context.mounted) return;
                                              setDialogState(() {
                                                devices.clear();
                                                devices.addAll(newDevices);
                                                devices.removeWhere((device) =>
                                                    device.name
                                                        .contains(appName));
                                              });
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                        'Connected to ${device.name}'),
                                                    duration:
                                                        Duration(seconds: 2),
                                                  ),
                                                );
                                              }
                                            } catch (e) {
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                        'Failed to connect: $e'),
                                                    duration:
                                                        Duration(seconds: 2),
                                                  ),
                                                );
                                              }
                                            }
                                          },
                                          child: Text('Connect'),
                                        ),
                                );
                              } else {
                                // Show unavailable saved device
                                final unavailableDeviceName =
                                    unavailableDeviceNames[
                                        index - devices.length];

                                return ListTile(
                                  leading: Icon(
                                    Icons.warning_amber,
                                    color: Colors.orange,
                                  ),
                                  title: Text(
                                    unavailableDeviceName,
                                    style: TextStyle(
                                      color: Colors.grey[600],
                                      decoration: TextDecoration.lineThrough,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'Unavailable',
                                    style: TextStyle(
                                      color: Colors.orange,
                                      fontSize: 12,
                                    ),
                                  ),
                                  trailing: TextButton(
                                    onPressed: () async {
                                      try {
                                        // Remove this device from the selected devices list
                                        final selectedDevices = widget.prefs
                                                ?.getStringList(
                                                    'selectedMidiDevices') ??
                                            [];
                                        selectedDevices
                                            .remove(unavailableDeviceName);
                                        await widget.prefs?.setStringList(
                                            'selectedMidiDevices',
                                            selectedDevices);

                                        // Recalculate unavailable devices
                                        final newSavedDeviceNames = widget.prefs
                                                ?.getStringList(
                                                    'selectedMidiDevices') ??
                                            [];
                                        final newAvailableDeviceNames =
                                            devices.map((d) => d.name).toSet();
                                        final newUnavailableDeviceNames =
                                            newSavedDeviceNames
                                                .where((name) =>
                                                    !newAvailableDeviceNames
                                                        .contains(name))
                                                .toList();

                                        setDialogState(() {
                                          unavailableDeviceNames.clear();
                                          unavailableDeviceNames.addAll(
                                              newUnavailableDeviceNames);
                                        });

                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                  'Removed $unavailableDeviceName from saved devices'),
                                              duration: Duration(seconds: 2),
                                            ),
                                          );
                                        }
                                      } catch (e) {
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content:
                                                  Text('Failed to remove: $e'),
                                              duration: Duration(seconds: 2),
                                            ),
                                          );
                                        }
                                      }
                                    },
                                    child: Text('Remove',
                                        style: TextStyle(color: Colors.red)),
                                  ),
                                );
                              }
                            },
                          ),
                  ),
                  SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    children: [
                      ElevatedButton.icon(
                        onPressed: () async {
                          try {
                            final newDevices = await _midiCommand.devices ?? [];
                            final newSavedDeviceNames = widget.prefs
                                    ?.getStringList('selectedMidiDevices') ??
                                [];
                            final newAvailableDeviceNames =
                                newDevices.map((d) => d.name).toSet();
                            final newUnavailableDeviceNames = newSavedDeviceNames
                                .where((name) =>
                                    !newAvailableDeviceNames.contains(name))
                                .toList();

                            if (!context.mounted) return;
                            setDialogState(() {
                              devices.clear();
                              devices.addAll(newDevices);
                              devices.removeWhere(
                                  (device) => device.name.contains(appName));
                              unavailableDeviceNames.clear();
                              unavailableDeviceNames
                                  .addAll(newUnavailableDeviceNames);
                            });
                          } catch (error) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                    content: Text('MIDI refresh failed: $error')),
                              );
                            }
                          }
                        },
                        icon: Icon(Icons.refresh),
                        label: Text('Refresh'),
                      ),
                      if (!kIsWeb)
                        TextButton(
                          onPressed: scanning || scanStarting ? null : () async {
                            setDialogState(() => scanStarting = true);
                            try {
                              await _midiCommand.startBluetooth();
                              await _midiCommand
                                  .waitUntilBluetoothIsInitialized()
                                  .timeout(const Duration(seconds: 10));
                              if (_midiCommand.bluetoothState !=
                                  BluetoothState.poweredOn) {
                                throw StateError(
                                  'Bluetooth is ${_midiCommand.bluetoothState.name}',
                                );
                              }
                              await _midiCommand.startScanningForBluetoothDevices();
                              if (!context.mounted) {
                                _midiCommand.stopScanningForBluetoothDevices();
                                return;
                              }
                              setDialogState(() => scanning = true);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Scanning for Bluetooth MIDI devices. '
                                      'Press Refresh to update the list.'),
                                ),
                              );
                            } catch (error) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text('Bluetooth scan failed: $error')),
                                );
                              } else {
                                debugPrint('Bluetooth scan failed: $error');
                              }
                            } finally {
                              if (context.mounted) {
                                setDialogState(() => scanStarting = false);
                              }
                            }
                          },
                          child: const Text('Scan Bluetooth'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              IconButton(
                icon: Icon(Icons.close, color: Colors.black),
                onPressed: () => Navigator.pop(context),
                tooltip: 'Close',
              ),
            ],
          );
        },
      ),
    );
    if (scanning) _midiCommand.stopScanningForBluetoothDevices();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Settings'),
        centerTitle: true,
        automaticallyImplyLeading: false, // Disable default back button
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4.0),
            child: IconButton(
              icon: Icon(Icons.cable),
              onPressed: _showConnectionPopup,
              tooltip: 'Connection',
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 4.0),
            child: IconButton(
              icon: Icon(Icons.keyboard),
              onPressed: _showControlsPopup,
              tooltip: 'Controls',
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 4.0),
            child: IconButton(
              icon: Icon(Icons.close),
              onPressed: () {
                Navigator.pop(context);
              },
              tooltip: 'Cancel',
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: IconButton(
              icon: Icon(Icons.check),
              onPressed: () async {
                await saveSettings();
                Navigator.pop(context);
              },
              tooltip: 'Save and Close',
            ),
          ),
        ],
      ),
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left side: Progression list and Chord list - now scrollable
          SizedBox(
            width: 400,
            child: SingleChildScrollView(
              controller: _leftSideScrollController,
              child: Column(
                children: [
                  // Progression List Section
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 8.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Progressions',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: Icon(Icons.add),
                              onPressed: isTextSong ? null : createNewProgression,
                              tooltip: 'Add Progression',
                              padding: EdgeInsets.zero,
                              constraints: BoxConstraints(),
                            ),
                            SizedBox(width: 4),
                            IconButton(
                              icon: Icon(Icons.copy),
                              onPressed: isTextSong ? null : duplicateProgression,
                              tooltip: 'Duplicate Progression',
                              padding: EdgeInsets.zero,
                              constraints: BoxConstraints(),
                            ),
                            SizedBox(width: 4),
                            IconButton(
                              icon: Icon(Icons.edit),
                              onPressed: isTextSong ? null : renameProgression,
                              tooltip: 'Rename Progression',
                              padding: EdgeInsets.zero,
                              constraints: BoxConstraints(),
                            ),
                            SizedBox(width: 4),
                            IconButton(
                              icon: Icon(Icons.delete),
                              onPressed: isTextSong ? null : deleteProgression,
                              tooltip: 'Delete Progression',
                              padding: EdgeInsets.zero,
                              constraints: BoxConstraints(),
                              color: Colors.red,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey, width: 3),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: Container(
                          color: Colors.white,
                          child: ReorderableListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            buildDefaultDragHandles: false,
                            itemCount: currentSongProgressionOrder.length,
                            onReorder: reorderProgressions,
                            itemBuilder: (context, index) =>
                                _buildProgressionListItem(index),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Chord List Section
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16.0, 8.0, 16.0, 8.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Chords',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        IconButton(
                          icon: Icon(Icons.add),
                          onPressed: isTextSong ? null : addChord,
                          tooltip: 'Add Chord',
                          padding: EdgeInsets.zero,
                          constraints: BoxConstraints(),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey, width: 3),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                            9), // Slightly smaller to fit inside border
                        child: Container(
                          color: Colors.white,
                          child: ReorderableListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            buildDefaultDragHandles: false,
                            itemCount: chords.length,
                            onReorder: reorderChords,
                            itemBuilder: (context, index) =>
                                _buildChordListItem(index),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          VerticalDivider(width: 1),

          // Right side: Song selector, Progression selector, Chord editor, and Instrument selector stacked
          Expanded(
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 0. Song Management Section
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Song',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: Icon(Icons.add),
                              onPressed: createNewSong,
                              tooltip: 'New Song',
                              padding: EdgeInsets.zero,
                              constraints: BoxConstraints(),
                            ),
                            SizedBox(width: 8),
                            IconButton(
                              icon: Icon(Icons.paste),
                              onPressed: importSongText,
                              tooltip: 'Import song text',
                              padding: EdgeInsets.zero,
                              constraints: BoxConstraints(),
                            ),
                            SizedBox(width: 8),
                            IconButton(
                              icon: Icon(Icons.copy),
                              onPressed: duplicateSong,
                              tooltip: 'Duplicate Song',
                              padding: EdgeInsets.zero,
                              constraints: BoxConstraints(),
                            ),
                            SizedBox(width: 8),
                            IconButton(
                              icon: Icon(Icons.edit),
                              onPressed: renameSong,
                              tooltip: 'Rename Song',
                              padding: EdgeInsets.zero,
                              constraints: BoxConstraints(),
                            ),
                            SizedBox(width: 8),
                            IconButton(
                              icon: Icon(Icons.delete),
                              onPressed: deleteSong,
                              tooltip: 'Delete Song',
                              padding: EdgeInsets.zero,
                              constraints: BoxConstraints(),
                              color: Colors.red,
                            ),
                          ],
                        ),
                      ],
                    ),
                    SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      decoration: InputDecoration(
                        labelText: 'Select Song',
                        contentPadding: EdgeInsets.symmetric(
                            vertical: 8.0, horizontal: 10.0),
                        isDense: true,
                      ),
                      value: currentSongName,
                      isExpanded: true,
                      items: savedSongs.keys
                          .map((name) => DropdownMenuItem(
                                value: name,
                                child:
                                    Text(name, style: TextStyle(fontSize: 14)),
                              ))
                          .toList(),
                      onChanged: (newValue) {
                        if (newValue != null) {
                          loadSong(newValue);
                        }
                      },
                    ),
                    SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Transpose',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        TextButton(
                          onPressed: _editTransposition,
                          child: Text(
                            transposition > 0
                                ? '+$transposition'
                                : '$transposition',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Transpose down one semitone',
                          onPressed: transposition > -24
                              ? () {
                                  setState(() {
                                    transposition--;
                                    (savedSongs[currentSongName] as Map<String,
                                            dynamic>)['transposition'] =
                                        transposition;
                                  });
                                }
                              : null,
                          icon: Icon(Icons.remove),
                        ),
                        Expanded(
                          child: Slider(
                            value: transposition.toDouble(),
                            min: -24,
                            max: 24,
                            divisions: 48,
                            label: transposition > 0
                                ? '+$transposition'
                                : '$transposition',
                            onChanged: (double value) {
                              setState(() {
                                transposition = value.round();
                                (savedSongs[currentSongName] as Map<String,
                                    dynamic>)['transposition'] = transposition;
                              });
                            },
                          ),
                        ),
                        IconButton(
                          tooltip: 'Transpose up one semitone',
                          onPressed: transposition < 24
                              ? () {
                                  setState(() {
                                    transposition++;
                                    (savedSongs[currentSongName] as Map<String,
                                            dynamic>)['transposition'] =
                                        transposition;
                                  });
                                }
                              : null,
                          icon: Icon(Icons.add),
                        ),
                      ],
                    ),

                    SizedBox(height: 24),
                    Divider(),
                    SizedBox(height: 16),

                    // 2. Chord Editor Section
                    isTextSong
                        ? const Text('Imported song chords cannot be edited.')
                        : selectedChordIndex == null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32.0),
                              child: Text(
                                  'Select a chord from the list to edit',
                                  style: TextStyle(color: Colors.grey)),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Edit Chord ${selectedChordIndex! + 1}',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: Icon(Icons.info_outline),
                                        onPressed: _showChordTypeInfo,
                                        tooltip: 'Chord type info',
                                      ),
                                      IconButton(
                                        icon: Icon(Icons.delete),
                                        onPressed: chords.length > 1
                                            ? () =>
                                                removeChord(selectedChordIndex!)
                                            : null,
                                        tooltip: 'Remove chord',
                                        color: Colors.red,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              SizedBox(height: 16),

                              // Key selector
                              Text('Root Note',
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500)),
                              SizedBox(height: 8),
                              SegmentedButton<String>(
                                showSelectedIcon: false,
                                style: ButtonStyle(
                                  padding: WidgetStateProperty.all(
                                    EdgeInsets.symmetric(horizontal: 4),
                                  ),
                                ),
                                segments: KeyCenter.values.map((k) {
                                  final displayName = k.name.contains('/')
                                      ? k.name.split('/')[0]
                                      : k.name;
                                  return ButtonSegment<String>(
                                    value: k.name,
                                    label: Text(displayName,
                                        style: TextStyle(fontSize: 11)),
                                  );
                                }).toList(),
                                selected: {chords[selectedChordIndex!]['key']!},
                                onSelectionChanged: (Set<String> newSelection) {
                                  updateChord(
                                    selectedChordIndex!,
                                    newSelection.first,
                                    chords[selectedChordIndex!]['type']!,
                                  );
                                },
                              ),
                              SizedBox(height: 24),

                              // Type selector
                              Text('Type',
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500)),
                              SizedBox(height: 8),
                              SegmentedButton<String>(
                                showSelectedIcon: false,
                                style: ButtonStyle(
                                  padding: WidgetStateProperty.all(
                                    EdgeInsets.symmetric(horizontal: 4),
                                  ),
                                ),
                                segments: ChordType.values
                                    .map((t) => ButtonSegment<String>(
                                          value: t.name,
                                          label: Text(
                                            t.symbol,
                                            style: TextStyle(fontSize: 12),
                                          ),
                                        ))
                                    .toList(),
                                selected: {
                                  chords[selectedChordIndex!]['type']!
                                },
                                onSelectionChanged: (Set<String> newSelection) {
                                  updateChord(
                                    selectedChordIndex!,
                                    chords[selectedChordIndex!]['key']!,
                                    newSelection.first,
                                  );
                                },
                              ),
                            ],
                          ),

                    SizedBox(height: 24),
                    Divider(),
                    SizedBox(height: 16),

                    // 3. Instrument Selector Section
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Instrument',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        Row(
                          children: [
                            Text('Enabled', style: TextStyle(fontSize: 14)),
                            SizedBox(width: 8),
                            Switch(
                              value: instrumentEnabled,
                              onChanged: (value) {
                                setState(() {
                                  instrumentEnabled = value;
                                });
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                    SizedBox(height: 8),
                    DropdownButtonFormField<Instrument>(
                      decoration: InputDecoration(
                        labelText: 'Select Instrument',
                        contentPadding: EdgeInsets.symmetric(
                            vertical: 8.0, horizontal: 10.0),
                        isDense: true,
                      ),
                      value: selectedInstrument,
                      isExpanded: true,
                      items: Instrument.values
                          .map((instrument) => DropdownMenuItem(
                                value: instrument,
                                child: Text(instrument.name,
                                    style: TextStyle(fontSize: 14)),
                              ))
                          .toList(),
                      onChanged: (newValue) {
                        setState(() {
                          selectedInstrument = newValue!;
                        });
                      },
                    ),

                    SizedBox(height: 24),
                    Divider(),
                    SizedBox(height: 16),

                    // 4. Velocity Boost Section
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Volume Boost',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        TextButton(
                          onPressed: _editVelocityBoost,
                          child: Text(
                            velocityBoost.toString(),
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Decrease volume boost',
                          onPressed: velocityBoost > 0
                              ? () {
                                  setState(() {
                                    velocityBoost--;
                                  });
                                }
                              : null,
                          icon: Icon(Icons.remove),
                        ),
                        Expanded(
                          child: Slider(
                            value: velocityBoost.toDouble(),
                            min: 0,
                            max: 10,
                            divisions: 10,
                            label: velocityBoost.toString(),
                            onChanged: (double value) {
                              setState(() {
                                velocityBoost = value.round();
                              });
                            },
                          ),
                        ),
                        IconButton(
                          tooltip: 'Increase volume boost',
                          onPressed: velocityBoost < 10
                              ? () {
                                  setState(() {
                                    velocityBoost++;
                                  });
                                }
                              : null,
                          icon: Icon(Icons.add),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Key capture dialog for binding keyboard keys
class KeyCaptureDialog extends StatefulWidget {
  final String label;
  final String? currentKey;
  final Function(String?) onKeyChanged;

  const KeyCaptureDialog({
    Key? key,
    required this.label,
    required this.currentKey,
    required this.onKeyChanged,
  }) : super(key: key);

  @override
  State<KeyCaptureDialog> createState() => _KeyCaptureDialogState();
}

class _KeyCaptureDialogState extends State<KeyCaptureDialog> {
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (FocusNode node, KeyEvent event) {
        if (event is KeyDownEvent) {
          print('Key pressed: ${event.logicalKey}');
          print('Key label: ${event.logicalKey.keyLabel}');

          final keyLabel = _getKeyLabel(event.logicalKey);
          print('Converted label: $keyLabel');

          // Check if user is pressing Escape to cancel
          if (event.logicalKey == LogicalKeyboardKey.escape) {
            // Cancel with Escape
            Navigator.pop(context);
            return KeyEventResult.handled;
          } else {
            // Capture key and immediately confirm
            widget.onKeyChanged(keyLabel);
            Navigator.pop(context);
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: PopScope(
        canPop: true,
        child: AlertDialog(
          title: Text('Press a key or switch for ${widget.label}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: 16),
              Container(
                padding: EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.blue[50],
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.blue, width: 2),
                ),
                child: Text(
                  'Press any key...',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey,
                  ),
                ),
              ),
              SizedBox(height: 12),
            ],
          ),
          actions: [
            IconButton(
              icon: Icon(Icons.close, color: Colors.black),
              onPressed: () => Navigator.pop(context),
              tooltip: 'Cancel',
            ),
          ],
        ),
      ),
    );
  }
}

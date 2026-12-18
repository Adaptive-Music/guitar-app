import 'package:flutter_application_1/special/enums.dart';

const songTextFontFamily = 'RobotoMono';

class SongTextChord {
  final KeyCenter key;
  final ChordType type;
  final int start;
  final int end;

  const SongTextChord(this.key, this.type, this.start, this.end);
}

class SongTextLine {
  final String section;
  final String chordText;
  final String lyrics;
  final List<SongTextChord> chords;

  const SongTextLine(this.section, this.chordText, this.lyrics, this.chords);
}

class SongText {
  final String text;
  final List<SongTextLine> lines;

  const SongText(this.text, this.lines);

  List<SongTextChord> get chords =>
      lines.expand((line) => line.chords).toList();

  SongTextLine lineForChord(int index) {
    for (final line in lines) {
      if (index < line.chords.length) return line;
      index -= line.chords.length;
    }
    throw RangeError.index(index, chords);
  }

  int indexInLine(int index) {
    for (final line in lines) {
      if (index < line.chords.length) return index;
      index -= line.chords.length;
    }
    throw RangeError.index(index, chords);
  }

  static SongText parse(String input) {
    final normalized = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final sourceLines = normalized.split('\n');
    final sectionRegex = RegExp(r'^\s*\[([^\[\]]+)\]\s*$');
    final firstSection = sourceLines.indexWhere(sectionRegex.hasMatch);
    if (firstSection < 0) {
      throw const FormatException('Add a section heading such as [Verse].');
    }

    final text = sourceLines.skip(firstSection).join('\n');
    final lines = <SongTextLine>[];
    var section = '';
    String? chordText;
    var lineChords = <SongTextChord>[];
    var lyrics = <String>[];

    void finishLine() {
      if (chordText != null) {
        lines.add(
            SongTextLine(section, chordText!, lyrics.join('\n'), lineChords));
      }
      chordText = null;
      lineChords = [];
      lyrics = [];
    }

    for (final line in sourceLines.skip(firstSection)) {
      final heading = sectionRegex.firstMatch(line);
      if (heading != null) {
        finishLine();
        section = heading[1]!.trim();
        continue;
      }
      final matches = RegExp(r'\S+')
          .allMatches(line)
          .where((match) => !RegExp(r'^[|()*]+$').hasMatch(match.group(0)!))
          .toList();
      final parsed = matches
          .map((match) => _parseChord(match.group(0)!, match.start, match.end))
          .toList();
      final isChordLine =
          matches.isNotEmpty && parsed.every((chord) => chord != null);
      if (isChordLine) {
        finishLine();
        chordText = line;
        lineChords = parsed.cast<SongTextChord>();
      } else {
        // Report unsupported chord symbols instead of silently dropping them.
        final looksLikeChordLine = matches.isNotEmpty &&
            matches.every((match) =>
                RegExp(r'^[A-G][#b♯♭]?(?:m|min|maj|dim|sus|add|[0-9+°])[\w+#♯♭°/-]*$')
                    .hasMatch(match.group(0)!) ||
                _parseChord(match.group(0)!, match.start, match.end) != null);
        if (looksLikeChordLine) {
          final invalid = matches[parsed.indexWhere((chord) => chord == null)];
          throw FormatException('Unsupported chord "${invalid.group(0)}".');
        }
        if (chordText != null) lyrics.add(line);
      }
    }
    finishLine();
    if (lines.isEmpty) {
      throw const FormatException(
          'No supported chords found after the first section.');
    }
    return SongText(text, lines);
  }
}

SongTextChord? _parseChord(String token, int start, int end) {
  var chordToken = token;
  var chordStart = start;
  var chordEnd = end;
  while (chordToken.startsWith('|') || chordToken.startsWith('(')) {
    chordToken = chordToken.substring(1);
    chordStart++;
  }
  while (chordToken.endsWith('|') ||
      chordToken.endsWith(')') ||
      chordToken.endsWith('*')) {
    chordToken = chordToken.substring(0, chordToken.length - 1);
    chordEnd--;
  }
  final match = RegExp(
          r'^([A-G])([#b♯♭]?)(?:(min|maj|dim|aug|sus|add|m|[0-9+°])([\w+#♯♭°-]*))?(?:/[A-G][#b♯♭]?)?$')
      .firstMatch(chordToken);
  if (match == null) return null;
  const roots = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11};
  final accidental = match[2]!;
  final offset = accidental == '#' || accidental == '♯'
      ? 1
      : accidental == 'b' || accidental == '♭'
          ? -1
          : 0;
  final key = KeyCenter.values[(roots[match[1]]! + offset + 12) % 12];
  final suffix = '${match[3] ?? ''}${match[4] ?? ''}';
  final type = switch (suffix) {
    '' || 'maj' => ChordType.major,
    'm' || 'min' => ChordType.minor,
    '7' => ChordType.dominantSeventh,
    'maj7' => ChordType.majorSeventh,
    'm7' || 'min7' => ChordType.minorSeventh,
    'sus2' => ChordType.suspendedSecond,
    'sus4' => ChordType.suspendedFourth,
    '6' || 'add6' => ChordType.addedSixth,
    'add9' => ChordType.addedNinth,
    'dim' => ChordType.diminished,
    _ when suffix.startsWith('m') && !suffix.startsWith('maj') =>
      ChordType.minor,
    _ when RegExp(r'^(?:7|9|11|13)').hasMatch(suffix) =>
      ChordType.dominantSeventh,
    _ => ChordType.major,
  };
  return SongTextChord(key, type, chordStart, chordEnd);
}

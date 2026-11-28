import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/song_text.dart';
import 'package:flutter_application_1/special/enums.dart';
import 'package:flutter_application_1/widgets/song_text_display.dart';

void main() {
  const source = 'Title and credits\n[Verse 1]\nC       G/B  Am7\n'
      'First lyric line\nSecond lyric line\n\n[Chorus]\nBb  F#sus4\n'
      'Another line';

  test('imports sections as one ordered progression and retains text', () {
    final song = SongText.parse(source);
    expect(song.text, source.substring(source.indexOf('[Verse 1]')));
    expect(song.chords.map((chord) => chord.key), [
      KeyCenter.cNat,
      KeyCenter.gNat,
      KeyCenter.aNat,
      KeyCenter.aSh,
      KeyCenter.fSh,
    ]);
    expect(song.chords.map((chord) => chord.type), [
      ChordType.major,
      ChordType.major,
      ChordType.minorSeventh,
      ChordType.major,
      ChordType.suspendedFourth,
    ]);
    expect(
        song.lineForChord(1).lyrics, 'First lyric line\nSecond lyric line\n');
    expect(song.lineForChord(3).section, 'Chorus');
    expect(song.indexInLine(3), 0);
  });

  test('rejects missing sections, missing chords and unsupported chords', () {
    expect(() => SongText.parse('C\nWords'), throwsFormatException);
    expect(() => SongText.parse('[Verse]\nWords'), throwsFormatException);
    expect(() => SongText.parse('[Verse]\nC   F#m7b5\nWords'),
        throwsFormatException);
  });

  test('handles instrumental lines and repeated chords', () {
    final song = SongText.parse('[Intro]\nC C\nG\n[Verse]\nF\nWords');
    expect(song.chords.length, 4);
    expect(song.lineForChord(0).lyrics, isEmpty);
    expect(song.lineForChord(1).chordText, 'C C');
    expect(song.indexInLine(1), 1);
    expect(song.lineForChord(3).lyrics, 'Words');
  });

  testWidgets('shows section, lyrics and highlights the selected occurrence',
      (tester) async {
    final song = SongText.parse(source);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SongTextDisplay(song: song, chordIndex: 1)),
    ));
    expect(find.text('Verse 1'), findsWidgets);
    expect(find.text('First lyric line\nSecond lyric line\n'), findsWidgets);
    final text = tester.widget<Text>(find
        .byWidgetPredicate(
          (widget) => widget is Text && widget.textSpan != null,
        )
        .last);
    final spans = (text.textSpan! as TextSpan).children!.cast<TextSpan>();
    expect(spans[1].text, 'G/B');
    expect(spans[1].style!.color, Colors.yellow);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SongTextDisplay(song: song, chordIndex: 3)),
    ));
    expect(find.text('Chorus'), findsWidgets);
    expect(find.text('Another line'), findsWidgets);
  });

  testWidgets('keeps the selected chord visible on long lines', (tester) async {
    final song = SongText.parse(
        '[Verse]\nC                   G                   Am\nWords');
    Widget display(int index) => MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 140,
                height: 150,
                child: SongTextDisplay(song: song, chordIndex: index),
              ),
            ),
          ),
        );
    await tester.pumpWidget(display(2));
    await tester.pump();
    final scroll = tester.widget<SingleChildScrollView>(
      find.byWidgetPredicate((widget) =>
          widget is SingleChildScrollView &&
          widget.scrollDirection == Axis.horizontal),
    );
    expect(scroll.controller!.offset, greaterThan(0));
    await tester.pumpWidget(display(0));
    await tester.pump();
    expect(scroll.controller!.offset, 0);
  });
}

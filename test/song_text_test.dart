import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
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

  test('rejects missing sections and missing chords', () {
    expect(() => SongText.parse('C\nWords'), throwsFormatException);
    expect(() => SongText.parse('[Verse]\nWords'), throwsFormatException);
  });

  test('simplifies unsupported chord types to a supported chord quality', () {
    final song = SongText.parse('[Verse]\nF#m7b5 Cmaj9 G9\nWords');
    expect(song.chords.map((chord) => chord.key), [
      KeyCenter.fSh,
      KeyCenter.cNat,
      KeyCenter.gNat,
    ]);
    expect(song.chords.map((chord) => chord.type), [
      ChordType.minor,
      ChordType.major,
      ChordType.dominantSeventh,
    ]);
  });

  test('imports chords surrounded by bar lines and with hyphenated suffixes',
      () {
    final song = SongText.parse('''[Verse]
|F     Gm7/F     |F     Gm7/F     |

      F        Am      Bb            Am
I see trees of green,      red roses too
      Db              Gm7/D      C7        F     B9-5 Bb6 C7
And I think to myself     what a wonderful world''');

    expect(song.chords.map((chord) => chord.key), [
      KeyCenter.fNat,
      KeyCenter.gNat,
      KeyCenter.fNat,
      KeyCenter.gNat,
      KeyCenter.fNat,
      KeyCenter.aNat,
      KeyCenter.aSh,
      KeyCenter.aNat,
      KeyCenter.cSh,
      KeyCenter.gNat,
      KeyCenter.cNat,
      KeyCenter.fNat,
      KeyCenter.bNat,
      KeyCenter.aSh,
      KeyCenter.cNat,
    ]);
    expect(song.chords.map((chord) => chord.type), [
      ChordType.major,
      ChordType.minorSeventh,
      ChordType.major,
      ChordType.minorSeventh,
      ChordType.major,
      ChordType.minor,
      ChordType.major,
      ChordType.minor,
      ChordType.major,
      ChordType.minorSeventh,
      ChordType.dominantSeventh,
      ChordType.major,
      ChordType.dominantSeventh,
      ChordType.addedSixth,
      ChordType.dominantSeventh,
    ]);
    final firstLine = song.lineForChord(0);
    expect(
        firstLine.chordText.substring(
            firstLine.chords.first.start, firstLine.chords.first.end),
        'F');
  });

  test('handles instrumental lines and repeated chords', () {
    final song = SongText.parse('[Intro]\nC C\nG\n[Verse]\nF\nWords');
    expect(song.chords.length, 4);
    expect(song.lineForChord(0).lyrics, isEmpty);
    expect(song.lineForChord(1).chordText, 'C C');
    expect(song.indexInLine(1), 1);
    expect(song.lineForChord(3).lyrics, 'Words');
  });

  test('imports footnote markers and parenthesized chords', () {
    final song = SongText.parse('''[Verse]
G A Bm G * D A D
First line
G* A (Bm) ( D )
Second line''');

    expect(song.chords.map((chord) => chord.key), [
      KeyCenter.gNat,
      KeyCenter.aNat,
      KeyCenter.bNat,
      KeyCenter.gNat,
      KeyCenter.dNat,
      KeyCenter.aNat,
      KeyCenter.dNat,
      KeyCenter.gNat,
      KeyCenter.aNat,
      KeyCenter.bNat,
      KeyCenter.dNat,
    ]);
    expect(song.lineForChord(0).lyrics, 'First line');
    final secondLine = song.lineForChord(7);
    expect(secondLine.lyrics, 'Second line');
    expect(
      secondLine.chords.map(
          (chord) => secondLine.chordText.substring(chord.start, chord.end)),
      ['G', 'A', 'Bm', 'D'],
    );
  });

  testWidgets('shows section, lyrics and highlights the selected occurrence',
      (tester) async {
    final song = SongText.parse(source);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SongTextDisplay(song: song, chordIndex: 1)),
    ));
    expect(find.text('Verse 1'), findsWidgets);
    expect(find.text('First lyric line\nSecond lyric line\n'), findsWidgets);
    final lyrics = tester.widget<Text>(
        find.text('First lyric line\nSecond lyric line\n').first);
    expect(lyrics.style!.fontFamily, songTextFontFamily);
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

  testWidgets('bundled font keeps lyrics and bold chords in equal columns',
      (tester) async {
    await tester.runAsync(() async {
      final loader = FontLoader(songTextFontFamily)
        ..addFont(rootBundle.load('assets/fonts/RobotoMono-Regular.ttf'))
        ..addFont(rootBundle.load('assets/fonts/RobotoMono-Bold.ttf'));
      await loader.load();
    });

    double width(String text, FontWeight weight) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: songTextFontFamily,
            fontSize: 24,
            fontWeight: weight,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final result = painter.width;
      painter.dispose();
      return result;
    }

    final column = width('i', FontWeight.normal);
    expect(column, closeTo(14.4, 0.1));
    expect(width('W', FontWeight.normal), closeTo(column, 0.01));
    expect(width(' ', FontWeight.normal), closeTo(column, 0.01));
    expect(width('G', FontWeight.bold), closeTo(column, 0.01));
  }, skip: kIsWeb);
}

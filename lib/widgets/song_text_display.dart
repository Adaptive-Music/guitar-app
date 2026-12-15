import 'package:flutter/material.dart';
import 'package:flutter_application_1/song_text.dart';

class SongTextDisplay extends StatefulWidget {
  final SongText song;
  final int chordIndex;

  const SongTextDisplay({
    super.key,
    required this.song,
    required this.chordIndex,
  });

  @override
  State<SongTextDisplay> createState() => _SongTextDisplayState();
}

class _SongTextDisplayState extends State<SongTextDisplay> {
  final ScrollController _horizontalController = ScrollController();
  static const textStyle = TextStyle(
    fontFamily: 'Courier New',
    fontFamilyFallback: ['Courier', 'monospace'],
    fontSize: 24,
  );

  @override
  void initState() {
    super.initState();
    _ensureChordVisible();
  }

  @override
  void didUpdateWidget(SongTextDisplay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song != widget.song ||
        oldWidget.chordIndex != widget.chordIndex) {
      _ensureChordVisible();
    }
  }

  void _ensureChordVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_horizontalController.hasClients) return;
      final line = widget.song.lineForChord(widget.chordIndex);
      final chord = line.chords[widget.song.indexInLine(widget.chordIndex)];
      double width(String text) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: textStyle),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final result = painter.width;
        painter.dispose();
        return result;
      }

      final start = width(line.chordText.substring(0, chord.start));
      final end = width(line.chordText.substring(0, chord.end));
      final position = _horizontalController.position;
      var offset = position.pixels;
      if (start < offset) {
        offset = start;
      } else if (end > offset + position.viewportDimension) {
        offset = end - position.viewportDimension;
      }
      _horizontalController.jumpTo(
          offset.clamp(position.minScrollExtent, position.maxScrollExtent));
    });
  }

  @override
  void dispose() {
    _horizontalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.song.lineForChord(widget.chordIndex);
    final selected = line.chords[widget.song.indexInLine(widget.chordIndex)];
    Widget outlined(
        {required String text, required bool chords, bool section = false}) {
      Widget layer(bool stroke) {
        final base = textStyle.copyWith(
          fontWeight: section ? FontWeight.bold : null,
          color: stroke ? null : Colors.white,
          foreground: stroke
              ? (Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 5
                ..strokeJoin = StrokeJoin.round
                ..color = Colors.black)
              : null,
        );
        if (!chords) return Text(text, style: base, softWrap: false);
        return Text.rich(
          TextSpan(style: base, children: [
            TextSpan(text: text.substring(0, selected.start)),
            TextSpan(
              text: text.substring(selected.start, selected.end),
              style: stroke
                  ? const TextStyle(fontWeight: FontWeight.bold)
                  : const TextStyle(
                      color: Colors.yellow, fontWeight: FontWeight.bold),
            ),
            TextSpan(text: text.substring(selected.end)),
          ]),
          softWrap: false,
        );
      }

      return Stack(children: [layer(true), layer(false)]);
    }

    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(40, 0, 40, 28),
        child: SingleChildScrollView(
          reverse: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              outlined(text: line.section, chords: false, section: true),
              SingleChildScrollView(
                controller: _horizontalController,
                scrollDirection: Axis.horizontal,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    outlined(text: line.chordText, chords: true),
                    outlined(text: line.lyrics, chords: false),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

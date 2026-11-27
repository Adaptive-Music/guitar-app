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
    color: Colors.black,
    fontFamily: 'monospace',
    fontSize: 18,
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
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(line.section,
                style: const TextStyle(
                    color: Colors.black,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            SingleChildScrollView(
              controller: _horizontalController,
              scrollDirection: Axis.horizontal,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(style: textStyle, children: [
                      TextSpan(
                          text: line.chordText.substring(0, selected.start)),
                      TextSpan(
                        text: line.chordText
                            .substring(selected.start, selected.end),
                        style: const TextStyle(
                          color: Colors.white,
                          backgroundColor: Colors.black,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      TextSpan(text: line.chordText.substring(selected.end)),
                    ]),
                    softWrap: false,
                  ),
                  Text(line.lyrics, style: textStyle, softWrap: false),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

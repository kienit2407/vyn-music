import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Renders a shareable Lyrics Card PNG (1 to 5 selected lines, matching
/// `aeri-mobile LyricsShare.kt`) using pure `dart:ui PictureRecorder` with zero
/// Material/Cupertino dependencies.
class LyricsCardPngExporter {
  const LyricsCardPngExporter();

  static const int maxLinesPerCard = 5;

  Future<Uint8List> renderLyricsCardPng({
    required String trackTitle,
    required String artistName,
    required List<String> selectedLines,
    int accentArgb = 0xFFFF3048,
  }) async {
    final cleanLines = selectedLines
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .take(maxLinesPerCard)
        .toList(growable: false);
    if (cleanLines.isEmpty) {
      throw ArgumentError('At least one lyric line is required.');
    }

    const width = 1080.0;
    const height = 1350.0;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(
      recorder,
      const ui.Rect.fromLTWH(0, 0, width, height),
    );

    final bgPaint = ui.Paint()
      ..shader = ui.Gradient.linear(
        const ui.Offset(0, 0),
        const ui.Offset(width, height),
        <ui.Color>[
          ui.Color(accentArgb).withValues(alpha: 0.72),
          const ui.Color(0xFF10121A),
        ],
      );
    canvas.drawRect(const ui.Rect.fromLTWH(0, 0, width, height), bgPaint);

    final cardRect = ui.RRect.fromRectAndRadius(
      const ui.Rect.fromLTWH(64, 120, width - 128, height - 240),
      const ui.Radius.circular(42),
    );
    canvas.drawRRect(cardRect, ui.Paint()..color = const ui.Color(0xB811131C));

    void draw(
      String text,
      double y, {
      double size = 48,
      ui.FontWeight weight = ui.FontWeight.w700,
      ui.Color color = const ui.Color(0xFFFFFFFF),
      int maxLines = 3,
    }) {
      final pb = ui.ParagraphBuilder(
        ui.ParagraphStyle(
          fontSize: size,
          fontWeight: weight,
          maxLines: maxLines,
          ellipsis: '…',
          height: 1.32,
        ),
      )
        ..pushStyle(ui.TextStyle(color: color, fontSize: size, fontWeight: weight))
        ..addText(text);
      final p = pb.build()
        ..layout(const ui.ParagraphConstraints(width: width - 224));
      canvas.drawParagraph(p, ui.Offset(112, y));
    }

    draw(trackTitle, 184, size: 42, weight: ui.FontWeight.w800, maxLines: 2);
    draw(
      artistName,
      250,
      size: 30,
      weight: ui.FontWeight.w500,
      color: const ui.Color(0xCCFFFFFF),
      maxLines: 1,
    );

    var cursorY = 390.0;
    for (final line in cleanLines) {
      draw(line, cursorY, size: 52, weight: ui.FontWeight.w700, maxLines: 2);
      cursorY += 136.0;
    }

    draw(
      'VYN MOBILE · LYRICS',
      1130,
      size: 24,
      weight: ui.FontWeight.w600,
      color: const ui.Color(0x99FFFFFF),
      maxLines: 1,
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(width.toInt(), height.toInt());
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('Failed to encode lyrics card PNG.');
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  Future<File> exportToFile({
    required Directory directory,
    required String fileName,
    required String trackTitle,
    required String artistName,
    required List<String> selectedLines,
    int accentArgb = 0xFFFF3048,
  }) async {
    if (!await directory.exists()) await directory.create(recursive: true);
    final bytes = await renderLyricsCardPng(
      trackTitle: trackTitle,
      artistName: artistName,
      selectedLines: selectedLines,
      accentArgb: accentArgb,
    );
    final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9_\-\.]'), '_');
    final target = File('${directory.path}/$safeName');
    final part = File('${target.path}.tmp');
    await part.writeAsBytes(bytes, flush: true);
    if (await target.exists()) await target.delete();
    return part.rename(target.path);
  }
}

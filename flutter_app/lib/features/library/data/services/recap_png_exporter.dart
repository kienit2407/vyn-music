import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Renders a real shareable Recap PNG card using `dart:ui` [ui.PictureRecorder]
/// (zero Material/Cupertino dependencies) and writes it atomically to disk.
class RecapPngExporter {
  const RecapPngExporter();

  Future<Uint8List> renderRecapPngBytes({
    required String periodLabel,
    required int totalMinutes,
    required int totalPlays,
    required String topArtist,
    required String topTrack,
    int accentArgb = 0xFFFF3048,
  }) async {
    const width = 1080.0;
    const height = 1350.0;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder, const ui.Rect.fromLTWH(0, 0, width, height));

    // Background gradient.
    final bgPaint = ui.Paint()
      ..shader = ui.Gradient.linear(
        const ui.Offset(0, 0),
        const ui.Offset(width, height),
        <ui.Color>[
          const ui.Color(0xFF0A0B0F),
          ui.Color(accentArgb).withValues(alpha: 0.42),
          const ui.Color(0xFF0A0B0F),
        ],
        const <double>[0.0, 0.5, 1.0],
      );
    canvas.drawRect(const ui.Rect.fromLTWH(0, 0, width, height), bgPaint);

    // Inner glass frame.
    final cardRect = ui.RRect.fromRectAndRadius(
      const ui.Rect.fromLTWH(72, 120, width - 144, height - 240),
      const ui.Radius.circular(40),
    );
    canvas.drawRRect(
      cardRect,
      ui.Paint()..color = const ui.Color(0xCC14161F),
    );
    canvas.drawRRect(
      cardRect,
      ui.Paint()
        ..color = const ui.Color(0x33FFFFFF)
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    void drawText(
      String text,
      double y, {
      double fontSize = 42,
      ui.FontWeight weight = ui.FontWeight.w600,
      ui.Color color = const ui.Color(0xFFF5F6FA),
    }) {
      final pb = ui.ParagraphBuilder(
        ui.ParagraphStyle(
          fontSize: fontSize,
          fontWeight: weight,
          maxLines: 2,
          ellipsis: '…',
        ),
      )
        ..pushStyle(ui.TextStyle(color: color, fontSize: fontSize, fontWeight: weight))
        ..addText(text);
      final p = pb.build()..layout(const ui.ParagraphConstraints(width: width - 240));
      canvas.drawParagraph(p, ui.Offset(120, y));
    }

    drawText(
      'VYN RECAP · $periodLabel',
      190,
      fontSize: 34,
      weight: ui.FontWeight.w700,
      color: ui.Color(accentArgb),
    );
    drawText('$totalMinutes min', 300, fontSize: 108, weight: ui.FontWeight.w800);
    drawText(
      '$totalPlays confirmed plays on this device',
      440,
      fontSize: 36,
      weight: ui.FontWeight.w500,
      color: const ui.Color(0xB3F5F6FA),
    );
    drawText(
      'TOP ARTIST',
      610,
      fontSize: 28,
      weight: ui.FontWeight.w700,
      color: const ui.Color(0x99F5F6FA),
    );
    drawText(topArtist, 660, fontSize: 52, weight: ui.FontWeight.w700);
    drawText(
      'TOP TRACK',
      830,
      fontSize: 28,
      weight: ui.FontWeight.w700,
      color: const ui.Color(0x99F5F6FA),
    );
    drawText(topTrack, 880, fontSize: 48, weight: ui.FontWeight.w700);
    drawText(
      'Generated locally by Vyn Mobile 1.1.0',
      1130,
      fontSize: 26,
      weight: ui.FontWeight.w400,
      color: const ui.Color(0x80F5F6FA),
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(width.toInt(), height.toInt());
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('Failed to encode Recap PNG bytes.');
      }
      return byteData.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  Future<File> exportToFile({
    required Directory directory,
    required String fileName,
    required String periodLabel,
    required int totalMinutes,
    required int totalPlays,
    required String topArtist,
    required String topTrack,
    int accentArgb = 0xFFFF3048,
  }) async {
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    final bytes = await renderRecapPngBytes(
      periodLabel: periodLabel,
      totalMinutes: totalMinutes,
      totalPlays: totalPlays,
      topArtist: topArtist,
      topTrack: topTrack,
      accentArgb: accentArgb,
    );
    final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9_\-\.]'), '_');
    final target = File('${directory.path}/$safeName');
    final temp = File('${target.path}.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    if (await target.exists()) await target.delete();
    return temp.rename(target.path);
  }
}

import 'dart:math' as math;
import 'dart:ui';

import 'vyn_icon_data.dart';
import 'vyn_icon_id.dart';

/// Hand-crafted original Vyn vector glyphs (24×24 optical grid):
/// Navigation, Playback, Queue, Audio, and Reaction groups (29 icons).
VynIconGeometry? buildPlaybackAndNavGeometry(
  VynIconId id,
  VynIconVariant variant,
) {
  final isFilled = variant == VynIconVariant.filled;
  final isSelected = variant == VynIconVariant.selected;
  final isActive = isFilled || isSelected;

  switch (id) {
    // 1. Acoustic-arch Home silhouette
    case VynIconId.house:
      final body = Path()
        ..moveTo(3.5, 10.6)
        ..lineTo(11.15, 4.1)
        ..quadraticBezierTo(12.0, 3.4, 12.85, 4.1)
        ..lineTo(20.5, 10.6)
        ..lineTo(20.5, 18.6)
        ..quadraticBezierTo(20.5, 20.5, 18.6, 20.5)
        ..lineTo(5.4, 20.5)
        ..quadraticBezierTo(3.5, 20.5, 3.5, 18.6)
        ..close();
      final arch = Path()
        ..moveTo(9.4, 20.5)
        ..lineTo(9.4, 15.2)
        ..quadraticBezierTo(12.0, 12.6, 14.6, 15.2)
        ..lineTo(14.6, 20.5);
      if (isActive) {
        final fill = Path.combine(
          PathOperation.difference,
          body,
          Path()
            ..addRRect(
              RRect.fromRectAndCorners(
                const Rect.fromLTRB(9.7, 13.8, 14.3, 20.6),
                topLeft: const Radius.circular(2.3),
                topRight: const Radius.circular(2.3),
              ),
            ),
        );
        return VynIconGeometry(fillPath: fill);
      }
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(body, Offset.zero)
          ..addPath(arch, Offset.zero),
      );

    // 2. Vinyl-inspired Explore compass
    case VynIconId.compass:
      final ring = Path()
        ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 8.8));
      final needle = Path()
        ..moveTo(15.6, 8.4)
        ..lineTo(13.8, 13.8)
        ..lineTo(8.4, 15.6)
        ..lineTo(10.2, 10.2)
        ..close();
      if (isActive) {
        final disc = Path.combine(PathOperation.difference, ring, needle);
        return VynIconGeometry(
          fillPath: disc,
          secondaryFillPath: needle,
        );
      }
      final spindle = Path()
        ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 1.0));
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(ring, Offset.zero)
          ..addPath(needle, Offset.zero),
        fillPath: spindle,
      );

    // 3. Vinyl-sleeve Library shelf
    case VynIconId.library:
      final stroke = Path()
        ..moveTo(4.2, 5.2)
        ..lineTo(4.2, 19.2)
        ..moveTo(9.0, 5.2)
        ..lineTo(9.0, 19.2)
        ..moveTo(13.8, 5.8)
        ..lineTo(19.4, 18.8);
      if (isActive) {
        final fill = Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTRB(3.2, 4.6, 6.4, 19.6),
              const Radius.circular(1.3),
            ),
          )
          ..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTRB(8.2, 4.6, 11.4, 19.6),
              const Radius.circular(1.3),
            ),
          )
          ..moveTo(13.2, 5.4)
          ..lineTo(16.1, 4.4)
          ..lineTo(20.6, 18.6)
          ..lineTo(17.7, 19.6)
          ..close();
        return VynIconGeometry(fillPath: fill);
      }
      return VynIconGeometry(strokePath: stroke);

    // 4. Precision Search loupe
    case VynIconId.search:
      final lens = Path()
        ..addOval(Rect.fromCircle(center: const Offset(10.6, 10.6), radius: 6.4));
      final handle = Path()
        ..moveTo(15.4, 15.4)
        ..lineTo(20.2, 20.2);
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(lens, Offset.zero)
          ..addPath(handle, Offset.zero),
        secondaryFillPath: isActive ? lens : null,
        strokeWeightMultiplier: isSelected ? 1.15 : 1.0,
      );

    // 5-8. Directional Chevrons
    case VynIconId.chevronLeft:
      return VynIconGeometry(
        strokePath: Path()
          ..moveTo(14.8, 6.2)
          ..lineTo(9.0, 12.0)
          ..lineTo(14.8, 17.8),
        strokeWeightMultiplier: isSelected ? 1.12 : 1.0,
      );
    case VynIconId.chevronRight:
      return VynIconGeometry(
        strokePath: Path()
          ..moveTo(9.2, 6.2)
          ..lineTo(15.0, 12.0)
          ..lineTo(9.2, 17.8),
        strokeWeightMultiplier: isSelected ? 1.12 : 1.0,
      );
    case VynIconId.chevronUp:
      return VynIconGeometry(
        strokePath: Path()
          ..moveTo(6.2, 14.8)
          ..lineTo(12.0, 9.0)
          ..lineTo(17.8, 14.8),
        strokeWeightMultiplier: isSelected ? 1.12 : 1.0,
      );
    case VynIconId.chevronDown:
      return VynIconGeometry(
        strokePath: Path()
          ..moveTo(6.2, 9.2)
          ..lineTo(12.0, 15.0)
          ..lineTo(17.8, 9.2),
        strokeWeightMultiplier: isSelected ? 1.12 : 1.0,
      );

    // 9. Vyn Play (softly chamfered symmetric optical-center acoustic triangle)
    case VynIconId.play:
      final tri = Path()
        ..moveTo(7.4, 5.6)
        ..quadraticBezierTo(7.4, 4.4, 8.5, 5.0)
        ..lineTo(18.9, 11.1)
        ..quadraticBezierTo(19.9, 12.0, 18.9, 12.9)
        ..lineTo(8.5, 19.0)
        ..quadraticBezierTo(7.4, 19.6, 7.4, 18.4)
        ..close();
      return isActive
          ? VynIconGeometry(fillPath: tri)
          : VynIconGeometry(strokePath: tri);

    // 10. Vyn Pause (twin rounded acoustic columns)
    case VynIconId.pause:
      final bars = Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(6.3, 4.8, 10.1, 19.2),
            const Radius.circular(1.7),
          ),
        )
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(13.9, 4.8, 17.7, 19.2),
            const Radius.circular(1.7),
          ),
        );
      return isActive
          ? VynIconGeometry(fillPath: bars)
          : VynIconGeometry(strokePath: bars);

    // 11. Skip Back
    case VynIconId.skipBack:
      final bar = Path()
        ..moveTo(6.0, 5.6)
        ..lineTo(6.0, 18.4);
      final tri = Path()
        ..moveTo(18.0, 6.2)
        ..lineTo(9.4, 12.0)
        ..lineTo(18.0, 17.8)
        ..close();
      return isActive
          ? VynIconGeometry(strokePath: bar, fillPath: tri)
          : VynIconGeometry(
              strokePath: Path()
                ..addPath(bar, Offset.zero)
                ..addPath(tri, Offset.zero),
            );

    // 12. Skip Forward
    case VynIconId.skipForward:
      final bar = Path()
        ..moveTo(18.0, 5.6)
        ..lineTo(18.0, 18.4);
      final tri = Path()
        ..moveTo(6.0, 6.2)
        ..lineTo(14.6, 12.0)
        ..lineTo(6.0, 17.8)
        ..close();
      return isActive
          ? VynIconGeometry(strokePath: bar, fillPath: tri)
          : VynIconGeometry(
              strokePath: Path()
                ..addPath(bar, Offset.zero)
                ..addPath(tri, Offset.zero),
            );

    // 13. Shuffle (selected adds unmistakable bottom anchor dot + bolder stroke)
    case VynIconId.shuffle:
      final paths = Path()
        ..moveTo(3.6, 7.6)
        ..lineTo(7.4, 7.6)
        ..cubicTo(10.6, 7.6, 12.6, 15.8, 16.0, 15.8)
        ..lineTo(20.0, 15.8)
        ..moveTo(3.6, 15.8)
        ..lineTo(7.4, 15.8)
        ..cubicTo(10.6, 15.8, 12.6, 7.6, 16.0, 7.6)
        ..lineTo(20.0, 7.6)
        // Top arrow head
        ..moveTo(17.4, 5.0)
        ..lineTo(20.2, 7.6)
        ..lineTo(17.4, 10.2)
        // Bottom arrow head
        ..moveTo(17.4, 13.2)
        ..lineTo(20.2, 15.8)
        ..lineTo(17.4, 18.4);
      final activeDot = isActive
          ? (Path()
              ..addOval(
                Rect.fromCircle(center: const Offset(12.0, 20.4), radius: 1.45),
              ))
          : null;
      return VynIconGeometry(
        strokePath: paths,
        fillPath: activeDot,
        strokeWeightMultiplier: isActive ? 1.15 : 1.0,
      );

    // 14. Repeat (selected adds centered acoustic dot + bolder stroke)
    case VynIconId.repeat:
      final loop = Path()
        ..moveTo(4.0, 11.4)
        ..lineTo(4.0, 9.6)
        ..quadraticBezierTo(4.0, 6.8, 6.8, 6.8)
        ..lineTo(19.6, 6.8)
        ..moveTo(16.8, 4.2)
        ..lineTo(19.8, 6.8)
        ..lineTo(16.8, 9.4)
        ..moveTo(20.0, 12.6)
        ..lineTo(20.0, 14.4)
        ..quadraticBezierTo(20.0, 17.2, 17.2, 17.2)
        ..lineTo(4.4, 17.2)
        ..moveTo(7.2, 14.6)
        ..lineTo(4.2, 17.2)
        ..lineTo(7.2, 19.8);
      final activeDot = isActive
          ? (Path()
              ..addOval(
                Rect.fromCircle(center: const Offset(12.0, 12.0), radius: 1.55),
              ))
          : null;
      return VynIconGeometry(
        strokePath: loop,
        fillPath: activeDot,
        strokeWeightMultiplier: isActive ? 1.15 : 1.0,
      );

    // 15. Repeat One (unmistakable geometric numeral "1" inside loop + badge fill when active)
    case VynIconId.repeat1:
      final loop = Path()
        ..moveTo(4.0, 11.2)
        ..lineTo(4.0, 9.4)
        ..quadraticBezierTo(4.0, 6.6, 6.8, 6.6)
        ..lineTo(19.6, 6.6)
        ..moveTo(16.8, 4.0)
        ..lineTo(19.8, 6.6)
        ..lineTo(16.8, 9.2)
        ..moveTo(20.0, 12.8)
        ..lineTo(20.0, 14.6)
        ..quadraticBezierTo(20.0, 17.4, 17.2, 17.4)
        ..lineTo(4.4, 17.4)
        ..moveTo(7.2, 14.8)
        ..lineTo(4.2, 17.4)
        ..lineTo(7.2, 20.0)
        // Crisp numeral "1" in center (calibrated for 16px legibility)
        ..moveTo(10.8, 10.6)
        ..lineTo(12.3, 9.3)
        ..lineTo(12.3, 14.7);
      final badge = isActive
          ? (Path()
              ..addRRect(
                RRect.fromRectAndRadius(
                  const Rect.fromLTRB(8.4, 8.6, 15.6, 15.4),
                  const Radius.circular(3.2),
                ),
              ))
          : null;
      return VynIconGeometry(
        strokePath: loop,
        secondaryFillPath: badge,
        strokeWeightMultiplier: isActive ? 1.15 : 1.0,
      );

    // 16-18. Volume 2 / 1 / Muted
    case VynIconId.volume2:
      final body = _speakerConePath();
      final waves = Path()
        ..addArc(
          Rect.fromCircle(center: const Offset(13.5, 12.0), radius: 3.3),
          -math.pi / 3.4,
          2 * math.pi / 3.4,
        )
        ..addArc(
          Rect.fromCircle(center: const Offset(13.5, 12.0), radius: 6.3),
          -math.pi / 3.2,
          2 * math.pi / 3.2,
        );
      return isActive
          ? VynIconGeometry(fillPath: body, strokePath: waves)
          : VynIconGeometry(
              strokePath: Path()
                ..addPath(body, Offset.zero)
                ..addPath(waves, Offset.zero),
            );

    case VynIconId.volume1:
      final body = _speakerConePath();
      final wave = Path()
        ..addArc(
          Rect.fromCircle(center: const Offset(13.5, 12.0), radius: 3.8),
          -math.pi / 3.4,
          2 * math.pi / 3.4,
        );
      return isActive
          ? VynIconGeometry(fillPath: body, strokePath: wave)
          : VynIconGeometry(
              strokePath: Path()
                ..addPath(body, Offset.zero)
                ..addPath(wave, Offset.zero),
            );

    case VynIconId.volumeX:
      final body = _speakerConePath();
      final cross = Path()
        ..moveTo(15.6, 9.4)
        ..lineTo(20.4, 14.6)
        ..moveTo(20.4, 9.4)
        ..lineTo(15.6, 14.6);
      return isActive
          ? VynIconGeometry(fillPath: body, strokePath: cross)
          : VynIconGeometry(
              strokePath: Path()
                ..addPath(body, Offset.zero)
                ..addPath(cross, Offset.zero),
            );

    // 19. Saved Heart (solid silhouette vs crisp outline — never color-only)
    case VynIconId.heart:
      final heart = Path()
        ..moveTo(12.0, 19.8)
        ..cubicTo(6.2, 15.8, 3.6, 12.4, 3.6, 8.8)
        ..cubicTo(3.6, 6.0, 5.8, 4.2, 8.4, 4.2)
        ..cubicTo(10.0, 4.2, 11.2, 5.0, 12.0, 6.2)
        ..cubicTo(12.8, 5.0, 14.0, 4.2, 15.6, 4.2)
        ..cubicTo(18.2, 4.2, 20.4, 6.0, 20.4, 8.8)
        ..cubicTo(20.4, 12.4, 17.8, 15.8, 12.0, 19.8)
        ..close();
      return isActive
          ? VynIconGeometry(fillPath: heart)
          : VynIconGeometry(strokePath: heart);

    // 20. Thumbs Down
    case VynIconId.thumbsDown:
      final cuff = Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(17.0, 4.6, 20.2, 13.4),
            const Radius.circular(1.3),
          ),
        );
      final hand = Path()
        ..moveTo(17.0, 13.4)
        ..lineTo(13.8, 19.4)
        ..quadraticBezierTo(13.1, 20.3, 12.0, 20.0)
        ..quadraticBezierTo(10.8, 19.6, 11.1, 18.0)
        ..lineTo(11.7, 14.6)
        ..lineTo(6.4, 14.6)
        ..quadraticBezierTo(4.2, 14.6, 4.5, 12.4)
        ..lineTo(5.6, 6.8)
        ..quadraticBezierTo(6.0, 4.8, 8.2, 4.8)
        ..lineTo(17.0, 4.8)
        ..close();
      return isActive
          ? VynIconGeometry(fillPath: hand, strokePath: cuff)
          : VynIconGeometry(
              strokePath: Path()
                ..addPath(cuff, Offset.zero)
                ..addPath(hand, Offset.zero),
            );

    // 21. Queue List Music
    case VynIconId.listMusic:
      final lines = Path()
        ..moveTo(4.0, 6.4)
        ..lineTo(14.5, 6.4)
        ..moveTo(4.0, 11.2)
        ..lineTo(12.2, 11.2)
        ..moveTo(4.0, 16.0)
        ..lineTo(10.0, 16.0)
        ..moveTo(16.6, 16.2)
        ..lineTo(16.6, 8.6)
        ..lineTo(20.4, 7.6);
      final noteHead = Path()
        ..addOval(Rect.fromCircle(center: const Offset(14.6, 16.8), radius: 2.1));
      return isActive
          ? VynIconGeometry(strokePath: lines, fillPath: noteHead)
          : VynIconGeometry(
              strokePath: Path()
                ..addPath(lines, Offset.zero)
                ..addPath(noteHead, Offset.zero),
            );

    // 22. List Plus (Add to queue)
    case VynIconId.listPlus:
      final path = Path()
        ..moveTo(4.0, 6.6)
        ..lineTo(16.5, 6.6)
        ..moveTo(4.0, 11.6)
        ..lineTo(14.2, 11.6)
        ..moveTo(4.0, 16.6)
        ..lineTo(10.6, 16.6)
        ..moveTo(17.2, 13.4)
        ..lineTo(17.2, 19.6)
        ..moveTo(14.1, 16.5)
        ..lineTo(20.3, 16.5);
      return VynIconGeometry(
        strokePath: path,
        strokeWeightMultiplier: isActive ? 1.12 : 1.0,
      );

    // 23. List Minus (Remove from queue — generous gap from row 3 for 16px clarity)
    case VynIconId.listMinus:
      final path = Path()
        ..moveTo(4.0, 6.6)
        ..lineTo(16.5, 6.6)
        ..moveTo(4.0, 11.6)
        ..lineTo(14.2, 11.6)
        ..moveTo(4.0, 16.6)
        ..lineTo(9.8, 16.6)
        ..moveTo(14.8, 16.6)
        ..lineTo(20.2, 16.6);
      return VynIconGeometry(
        strokePath: path,
        strokeWeightMultiplier: isActive ? 1.12 : 1.0,
      );

    // 24. Acoustic Recognition / Vocal Mark (distinct from generic voice search)
    case VynIconId.micVocal:
      final capsule = Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(9.4, 4.6, 14.6, 14.2),
            const Radius.circular(2.6),
          ),
        );
      final wavesAndStem = Path()
        ..moveTo(12.0, 14.4)
        ..lineTo(12.0, 19.6)
        ..moveTo(9.2, 19.6)
        ..lineTo(14.8, 19.6)
        // Twin acoustic recognition arcs flanking the capsule
        ..addArc(
          Rect.fromCircle(center: const Offset(12.0, 9.4), radius: 5.8),
          -math.pi / 4.2,
          2 * math.pi / 4.2,
        )
        ..addArc(
          Rect.fromCircle(center: const Offset(12.0, 9.4), radius: 5.8),
          math.pi - math.pi / 4.2,
          2 * math.pi / 4.2,
        )
        ..addArc(
          Rect.fromCircle(center: const Offset(12.0, 9.4), radius: 8.4),
          -math.pi / 5.0,
          2 * math.pi / 5.0,
        )
        ..addArc(
          Rect.fromCircle(center: const Offset(12.0, 9.4), radius: 8.4),
          math.pi - math.pi / 5.0,
          2 * math.pi / 5.0,
        );
      return isActive
          ? VynIconGeometry(fillPath: capsule, strokePath: wavesAndStem)
          : VynIconGeometry(
              strokePath: Path()
                ..addPath(capsule, Offset.zero)
                ..addPath(wavesAndStem, Offset.zero),
            );

    // 25. Start Radio (concentric broadcast arcs + emitter node)
    case VynIconId.radio:
      final waves = Path()
        ..addArc(
          Rect.fromCircle(center: const Offset(12.0, 12.0), radius: 4.8),
          -math.pi / 3.4,
          2 * math.pi / 3.4,
        )
        ..addArc(
          Rect.fromCircle(center: const Offset(12.0, 12.0), radius: 4.8),
          math.pi - math.pi / 3.4,
          2 * math.pi / 3.4,
        )
        ..addArc(
          Rect.fromCircle(center: const Offset(12.0, 12.0), radius: 8.2),
          -math.pi / 3.2,
          2 * math.pi / 3.2,
        )
        ..addArc(
          Rect.fromCircle(center: const Offset(12.0, 12.0), radius: 8.2),
          math.pi - math.pi / 3.2,
          2 * math.pi / 3.2,
        );
      final emitter = Path()
        ..addOval(
          Rect.fromCircle(
            center: const Offset(12.0, 12.0),
            radius: isActive ? 2.2 : 1.7,
          ),
        );
      return VynIconGeometry(strokePath: waves, fillPath: emitter);

    // 26. Pin
    case VynIconId.pin:
      final head = Path()
        ..moveTo(9.2, 4.4)
        ..lineTo(14.8, 4.4)
        ..lineTo(14.2, 10.0)
        ..lineTo(17.2, 12.8)
        ..lineTo(6.8, 12.8)
        ..lineTo(9.8, 10.0)
        ..close();
      final stem = Path()
        ..moveTo(12.0, 12.8)
        ..lineTo(12.0, 19.8);
      return isActive
          ? VynIconGeometry(fillPath: head, strokePath: stem)
          : VynIconGeometry(
              strokePath: Path()
                ..addPath(head, Offset.zero)
                ..addPath(stem, Offset.zero),
            );

    // 27. Pin Off (complete silhouette broken cleanly across the slash)
    case VynIconId.pinOff:
      final path = Path()
        ..moveTo(9.2, 4.6)
        ..lineTo(14.8, 4.6)
        ..lineTo(14.2, 9.8)
        ..lineTo(16.8, 12.6)
        ..moveTo(9.5, 7.2)
        ..lineTo(9.8, 10.0)
        ..lineTo(6.8, 12.6)
        ..lineTo(12.2, 12.6)
        ..moveTo(12.0, 12.8)
        ..lineTo(12.0, 19.6)
        ..moveTo(4.2, 4.2)
        ..lineTo(19.8, 19.8);
      return VynIconGeometry(strokePath: path);

    // 28. Picture-in-Picture
    case VynIconId.pictureInPicture:
      final outer = Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(3.4, 4.8, 20.6, 19.2),
            const Radius.circular(2.6),
          ),
        );
      final inset = Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(11.4, 11.4, 18.4, 16.8),
            const Radius.circular(1.4),
          ),
        );
      return isActive
          ? VynIconGeometry(strokePath: outer, fillPath: inset)
          : VynIconGeometry(
              strokePath: Path()
                ..addPath(outer, Offset.zero)
                ..addPath(inset, Offset.zero),
            );

    // 29. Maximize / Fullscreen
    case VynIconId.maximize2:
      final path = Path()
        ..moveTo(14.4, 4.4)
        ..lineTo(19.6, 4.4)
        ..lineTo(19.6, 9.6)
        ..moveTo(19.2, 4.8)
        ..lineTo(13.8, 10.2)
        ..moveTo(9.6, 19.6)
        ..lineTo(4.4, 19.6)
        ..lineTo(4.4, 14.4)
        ..moveTo(4.8, 19.2)
        ..lineTo(10.2, 13.8);
      return VynIconGeometry(
        strokePath: path,
        strokeWeightMultiplier: isActive ? 1.12 : 1.0,
      );

    default:
      return null;
  }
}

Path _speakerConePath() {
  return Path()
    ..moveTo(4.2, 9.2)
    ..lineTo(7.8, 9.2)
    ..lineTo(12.2, 5.4)
    ..lineTo(12.2, 18.6)
    ..lineTo(7.8, 14.8)
    ..lineTo(4.2, 14.8)
    ..close();
}

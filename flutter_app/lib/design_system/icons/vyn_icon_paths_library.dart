import 'dart:math' as math;
import 'dart:ui';

import 'vyn_icon_data.dart';
import 'vyn_icon_id.dart';

/// Hand-crafted original Vyn vector glyphs (24×24 optical grid):
/// Devices, Actions, Library, Offline, Account, and Status groups (26 icons).
VynIconGeometry? buildLibraryAndDeviceGeometry(
  VynIconId id,
  VynIconVariant variant,
) {
  final isActive =
      variant == VynIconVariant.filled || variant == VynIconVariant.selected;

  switch (id) {
    // 30. Monitor + Speaker output
    case VynIconId.monitorSpeaker:
      final screen = Path()
        ..moveTo(4.4, 15.6)
        ..lineTo(4.4, 7.2)
        ..quadraticBezierTo(4.4, 5.4, 6.2, 5.4)
        ..lineTo(12.0, 5.4)
        ..moveTo(4.4, 15.6)
        ..lineTo(11.4, 15.6)
        ..moveTo(7.2, 18.8)
        ..lineTo(11.0, 18.8);
      final speaker = Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(13.2, 5.0, 20.2, 19.2),
            const Radius.circular(2.0),
          ),
        );
      final woofer = Path()
        ..addOval(Rect.fromCircle(center: const Offset(16.7, 14.6), radius: 1.8));
      final tweeter = Path()
        ..addOval(Rect.fromCircle(center: const Offset(16.7, 8.8), radius: 0.9));
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(screen, Offset.zero)
          ..addPath(speaker, Offset.zero)
          ..addPath(woofer, Offset.zero),
        fillPath: tweeter,
        secondaryFillPath: isActive ? speaker : null,
      );

    // 31. AirPlay
    case VynIconId.airplay:
      final frame = Path()
        ..moveTo(6.4, 15.4)
        ..lineTo(5.2, 15.4)
        ..quadraticBezierTo(3.6, 15.4, 3.6, 13.8)
        ..lineTo(3.6, 6.6)
        ..quadraticBezierTo(3.6, 5.0, 5.2, 5.0)
        ..lineTo(18.8, 5.0)
        ..quadraticBezierTo(20.4, 5.0, 20.4, 6.6)
        ..lineTo(20.4, 13.8)
        ..quadraticBezierTo(20.4, 15.4, 18.8, 15.4)
        ..lineTo(17.6, 15.4);
      final pointer = Path()
        ..moveTo(12.0, 13.4)
        ..lineTo(16.4, 19.2)
        ..lineTo(7.6, 19.2)
        ..close();
      return isActive
          ? VynIconGeometry(strokePath: frame, fillPath: pointer)
          : VynIconGeometry(
              strokePath: Path()
                ..addPath(frame, Offset.zero)
                ..addPath(pointer, Offset.zero),
            );

    // 32. Cast
    case VynIconId.cast:
      final frame = Path()
        ..moveTo(3.6, 8.2)
        ..lineTo(3.6, 6.6)
        ..quadraticBezierTo(3.6, 5.0, 5.2, 5.0)
        ..lineTo(18.8, 5.0)
        ..quadraticBezierTo(20.4, 5.0, 20.4, 6.6)
        ..lineTo(20.4, 17.4)
        ..quadraticBezierTo(20.4, 19.0, 18.8, 19.0)
        ..lineTo(14.2, 19.0)
        ..addArc(
          Rect.fromCircle(center: const Offset(3.8, 19.0), radius: 3.6),
          -math.pi / 2,
          math.pi / 2,
        )
        ..addArc(
          Rect.fromCircle(center: const Offset(3.8, 19.0), radius: 7.0),
          -math.pi / 2,
          math.pi / 2,
        );
      final dot = Path()
        ..addOval(Rect.fromCircle(center: const Offset(4.2, 18.6), radius: 1.1));
      return VynIconGeometry(
        strokePath: frame,
        fillPath: dot,
        strokeWeightMultiplier: isActive ? 1.12 : 1.0,
      );

    // 33. Close X
    case VynIconId.x:
      return VynIconGeometry(
        strokePath: Path()
          ..moveTo(6.2, 6.2)
          ..lineTo(17.8, 17.8)
          ..moveTo(17.8, 6.2)
          ..lineTo(6.2, 17.8),
        strokeWeightMultiplier: isActive ? 1.12 : 1.0,
      );

    // 34. Listening History (arrowhead anchored exactly at arc start point)
    case VynIconId.history:
      const startAngle = -math.pi * 0.78;
      const cx = 12.2;
      const cy = 12.0;
      const radius = 7.4;
      final ax = cx + radius * math.cos(startAngle);
      final ay = cy + radius * math.sin(startAngle);
      final path = Path()
        ..addArc(
          Rect.fromCircle(center: const Offset(cx, cy), radius: radius),
          startAngle,
          math.pi * 1.66,
        )
        ..moveTo(ax - 0.8, ay - 2.6)
        ..lineTo(ax, ay)
        ..lineTo(ax + 2.8, ay + 0.3)
        ..moveTo(cx, 8.2)
        ..lineTo(cx, cy)
        ..lineTo(15.2, 14.0);
      return VynIconGeometry(strokePath: path);

    // 35. Delete Trash
    case VynIconId.trash2:
      final lid = Path()
        ..moveTo(4.4, 6.8)
        ..lineTo(19.6, 6.8)
        ..moveTo(9.4, 6.8)
        ..lineTo(9.4, 4.8)
        ..quadraticBezierTo(9.4, 4.0, 10.4, 4.0)
        ..lineTo(13.6, 4.0)
        ..quadraticBezierTo(14.6, 4.0, 14.6, 4.8)
        ..lineTo(14.6, 6.8);
      final bin = Path()
        ..moveTo(6.2, 6.8)
        ..lineTo(7.1, 18.4)
        ..quadraticBezierTo(7.2, 19.8, 8.8, 19.8)
        ..lineTo(15.2, 19.8)
        ..quadraticBezierTo(16.8, 19.8, 16.9, 18.4)
        ..lineTo(17.8, 6.8);
      final binFill = Path()
        ..addPath(bin, Offset.zero)
        ..close();
      final ribs = Path()
        ..moveTo(10.2, 10.4)
        ..lineTo(10.4, 16.4)
        ..moveTo(13.8, 10.4)
        ..lineTo(13.6, 16.4);
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(lid, Offset.zero)
          ..addPath(bin, Offset.zero)
          ..addPath(ribs, Offset.zero),
        secondaryFillPath: isActive ? binFill : null,
      );

    // 36. More Options (Vertical Ellipsis)
    case VynIconId.ellipsisVertical:
      final r = isActive ? 1.75 : 1.55;
      final dots = Path()
        ..addOval(Rect.fromCircle(center: const Offset(12.0, 5.8), radius: r))
        ..addOval(Rect.fromCircle(center: const Offset(12.0, 12.0), radius: r))
        ..addOval(Rect.fromCircle(center: const Offset(12.0, 18.2), radius: r));
      return VynIconGeometry(fillPath: dots);

    // 37. List Checks (Multi-select)
    case VynIconId.listChecks:
      final path = Path()
        ..moveTo(4.0, 7.2)
        ..lineTo(5.6, 8.8)
        ..lineTo(8.6, 5.6)
        ..moveTo(4.0, 14.2)
        ..lineTo(5.6, 15.8)
        ..lineTo(8.6, 12.6)
        ..moveTo(11.6, 7.2)
        ..lineTo(20.0, 7.2)
        ..moveTo(11.6, 12.2)
        ..lineTo(20.0, 12.2)
        ..moveTo(11.6, 17.2)
        ..lineTo(20.0, 17.2);
      return VynIconGeometry(strokePath: path);

    // 38. Vinyl Disc (Vyn signature grooves + spindle)
    case VynIconId.disc3:
      final outer = Path()
        ..addOval(Rect.fromCircle(center: const Offset(12.0, 12.0), radius: 8.8));
      final grooves = Path()
        ..addArc(
          Rect.fromCircle(center: const Offset(12.0, 12.0), radius: 5.5),
          -math.pi * 0.85,
          math.pi * 0.55,
        )
        ..addArc(
          Rect.fromCircle(center: const Offset(12.0, 12.0), radius: 5.5),
          math.pi * 0.15,
          math.pi * 0.55,
        );
      final spindle = Path()
        ..addOval(Rect.fromCircle(center: const Offset(12.0, 12.0), radius: 2.1));
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(outer, Offset.zero)
          ..addPath(grooves, Offset.zero)
          ..addPath(spindle, Offset.zero),
        secondaryFillPath: isActive ? outer : null,
      );

    // 39. Artist / User
    case VynIconId.user:
      final head = Path()
        ..addOval(Rect.fromCircle(center: const Offset(12.0, 8.2), radius: 3.6));
      final shoulders = Path()
        ..moveTo(4.8, 19.6)
        ..cubicTo(4.8, 15.6, 8.0, 14.0, 12.0, 14.0)
        ..cubicTo(16.0, 14.0, 19.2, 15.6, 19.2, 19.6);
      return isActive
          ? VynIconGeometry(fillPath: head, strokePath: shoulders)
          : VynIconGeometry(
              strokePath: Path()
                ..addPath(head, Offset.zero)
                ..addPath(shoulders, Offset.zero),
            );

    // 40. Settings (Hexagonal precision audio dial)
    case VynIconId.settings:
      final hex = Path();
      for (var i = 0; i < 6; i++) {
        final angle = (math.pi / 3.0) * i - math.pi / 6.0;
        final x = 12.0 + 8.4 * math.cos(angle);
        final y = 12.0 + 8.4 * math.sin(angle);
        if (i == 0) {
          hex.moveTo(x, y);
        } else {
          hex.lineTo(x, y);
        }
      }
      hex.close();
      final center = Path()
        ..addOval(Rect.fromCircle(center: const Offset(12.0, 12.0), radius: 3.0));
      if (isActive) {
        return VynIconGeometry(
          fillPath: Path.combine(PathOperation.difference, hex, center),
        );
      }
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(hex, Offset.zero)
          ..addPath(center, Offset.zero),
      );

    // 41. Sign Out
    case VynIconId.logOut:
      final path = Path()
        ..moveTo(10.2, 4.8)
        ..lineTo(6.4, 4.8)
        ..quadraticBezierTo(4.6, 4.8, 4.6, 6.6)
        ..lineTo(4.6, 17.4)
        ..quadraticBezierTo(4.6, 19.2, 6.4, 19.2)
        ..lineTo(10.2, 19.2)
        ..moveTo(15.6, 8.2)
        ..lineTo(19.6, 12.0)
        ..lineTo(15.6, 15.8)
        ..moveTo(19.2, 12.0)
        ..lineTo(9.4, 12.0);
      return VynIconGeometry(strokePath: path);

    // 42. Song Note
    case VynIconId.music:
      final stem = Path()
        ..moveTo(9.4, 17.0)
        ..lineTo(9.4, 6.6)
        ..lineTo(19.2, 4.8)
        ..lineTo(19.2, 15.0);
      final heads = Path()
        ..addOval(Rect.fromCircle(center: const Offset(7.2, 17.2), radius: 2.3))
        ..addOval(Rect.fromCircle(center: const Offset(17.0, 15.2), radius: 2.3));
      return isActive
          ? VynIconGeometry(strokePath: stem, fillPath: heads)
          : VynIconGeometry(
              strokePath: Path()
                ..addPath(stem, Offset.zero)
                ..addPath(heads, Offset.zero),
            );

    // 43. Smart Recommendations Sparkles
    case VynIconId.sparkles:
      final mainStar = Path()
        ..moveTo(10.6, 3.8)
        ..quadraticBezierTo(11.4, 10.6, 17.6, 11.4)
        ..quadraticBezierTo(11.4, 12.2, 10.6, 19.0)
        ..quadraticBezierTo(9.8, 12.2, 3.6, 11.4)
        ..quadraticBezierTo(9.8, 10.6, 10.6, 3.8)
        ..close();
      final miniStar = Path()
        ..moveTo(18.0, 14.8)
        ..lineTo(18.0, 20.0)
        ..moveTo(15.4, 17.4)
        ..lineTo(20.6, 17.4);
      return isActive
          ? VynIconGeometry(fillPath: mainStar, strokePath: miniStar)
          : VynIconGeometry(
              strokePath: Path()
                ..addPath(mainStar, Offset.zero)
                ..addPath(miniStar, Offset.zero),
            );

    // 44. Check
    case VynIconId.check:
      return VynIconGeometry(
        strokePath: Path()
          ..moveTo(5.0, 12.4)
          ..lineTo(9.8, 17.2)
          ..lineTo(19.2, 7.2),
        strokeWeightMultiplier: isActive ? 1.15 : 1.0,
      );

    // 45. Circle User (Account)
    case VynIconId.circleUser:
      final ring = Path()
        ..addOval(Rect.fromCircle(center: const Offset(12.0, 12.0), radius: 8.8));
      final head = Path()
        ..addOval(Rect.fromCircle(center: const Offset(12.0, 9.4), radius: 2.6));
      final shoulders = Path()
        ..moveTo(6.8, 18.4)
        ..cubicTo(7.8, 15.6, 9.8, 14.6, 12.0, 14.6)
        ..cubicTo(14.2, 14.6, 16.2, 15.6, 17.2, 18.4);
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(ring, Offset.zero)
          ..addPath(head, Offset.zero)
          ..addPath(shoulders, Offset.zero),
        secondaryFillPath: isActive ? ring : null,
      );

    // 46. Expand (4 outward corners)
    case VynIconId.expand:
      final path = Path()
        ..moveTo(4.6, 9.0)
        ..lineTo(4.6, 4.6)
        ..lineTo(9.0, 4.6)
        ..moveTo(15.0, 4.6)
        ..lineTo(19.4, 4.6)
        ..lineTo(19.4, 9.0)
        ..moveTo(19.4, 15.0)
        ..lineTo(19.4, 19.4)
        ..lineTo(15.0, 19.4)
        ..moveTo(9.0, 19.4)
        ..lineTo(4.6, 19.4)
        ..lineTo(4.6, 15.0);
      return VynIconGeometry(strokePath: path);

    // 47. Shrink (4 inward corners)
    case VynIconId.shrink:
      final path = Path()
        ..moveTo(4.6, 9.4)
        ..lineTo(9.4, 9.4)
        ..lineTo(9.4, 4.6)
        ..moveTo(19.4, 9.4)
        ..lineTo(14.6, 9.4)
        ..lineTo(14.6, 4.6)
        ..moveTo(19.4, 14.6)
        ..lineTo(14.6, 14.6)
        ..lineTo(14.6, 19.4)
        ..moveTo(4.6, 14.6)
        ..lineTo(9.4, 14.6)
        ..lineTo(9.4, 19.4);
      return VynIconGeometry(strokePath: path);

    // 48. Upload
    case VynIconId.upload:
      final path = Path()
        ..moveTo(12.0, 15.2)
        ..lineTo(12.0, 5.2)
        ..moveTo(7.8, 9.2)
        ..lineTo(12.0, 5.0)
        ..lineTo(16.2, 9.2)
        ..moveTo(4.6, 15.6)
        ..lineTo(4.6, 17.6)
        ..quadraticBezierTo(4.6, 19.4, 6.4, 19.4)
        ..lineTo(17.6, 19.4)
        ..quadraticBezierTo(19.4, 19.4, 19.4, 17.6)
        ..lineTo(19.4, 15.6);
      return VynIconGeometry(strokePath: path);

    // 49. Users (Jam Session)
    case VynIconId.users:
      final path = Path()
        ..addOval(Rect.fromCircle(center: const Offset(9.2, 8.4), radius: 3.1))
        ..moveTo(3.6, 19.0)
        ..cubicTo(3.6, 15.4, 6.2, 14.0, 9.2, 14.0)
        ..cubicTo(12.2, 14.0, 14.8, 15.4, 14.8, 19.0)
        ..addArc(
          Rect.fromCircle(center: const Offset(15.2, 8.4), radius: 2.8),
          -math.pi / 2.2,
          math.pi,
        )
        ..moveTo(16.4, 14.4)
        ..cubicTo(18.6, 14.8, 20.4, 16.2, 20.4, 19.0);
      return VynIconGeometry(strokePath: path);

    // 50. Copy
    case VynIconId.copy:
      final front = Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(8.4, 8.4, 19.4, 19.4),
            const Radius.circular(2.4),
          ),
        );
      final back = Path()
        ..moveTo(6.0, 15.6)
        ..quadraticBezierTo(4.6, 15.6, 4.6, 14.2)
        ..lineTo(4.6, 6.4)
        ..quadraticBezierTo(4.6, 4.6, 6.4, 4.6)
        ..lineTo(14.2, 4.6)
        ..quadraticBezierTo(15.6, 4.6, 15.6, 6.0);
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(front, Offset.zero)
          ..addPath(back, Offset.zero),
        secondaryFillPath: isActive ? front : null,
      );

    // 51. Link (Aeri Link)
    case VynIconId.link:
      final path = Path()
        ..moveTo(10.2, 13.8)
        ..lineTo(13.8, 10.2)
        ..moveTo(9.4, 16.4)
        ..lineTo(7.8, 18.0)
        ..cubicTo(6.2, 19.6, 4.4, 17.8, 6.0, 16.2)
        ..lineTo(8.2, 14.0)
        ..moveTo(14.6, 7.6)
        ..lineTo(16.2, 6.0)
        ..cubicTo(17.8, 4.4, 19.6, 6.2, 18.0, 7.8)
        ..lineTo(15.8, 10.0);
      return VynIconGeometry(strokePath: path);

    // 52. Crown (Top Charts)
    case VynIconId.crown:
      final crown = Path()
        ..moveTo(4.2, 17.6)
        ..lineTo(3.8, 7.8)
        ..lineTo(8.4, 11.4)
        ..lineTo(12.0, 5.6)
        ..lineTo(15.6, 11.4)
        ..lineTo(20.2, 7.8)
        ..lineTo(19.8, 17.6)
        ..close();
      return isActive
          ? VynIconGeometry(fillPath: crown)
          : VynIconGeometry(strokePath: crown);

    // 53. Headphones
    case VynIconId.headphones:
      final band = Path()
        ..addArc(
          Rect.fromCircle(center: const Offset(12.0, 12.4), radius: 7.8),
          math.pi,
          math.pi,
        )
        ..moveTo(4.2, 12.4)
        ..lineTo(4.2, 15.6)
        ..moveTo(19.8, 12.4)
        ..lineTo(19.8, 15.6);
      final cups = Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(4.2, 13.0, 7.8, 19.2),
            const Radius.circular(1.8),
          ),
        )
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(16.2, 13.0, 19.8, 19.2),
            const Radius.circular(1.8),
          ),
        );
      return isActive
          ? VynIconGeometry(strokePath: band, fillPath: cups)
          : VynIconGeometry(
              strokePath: Path()
                ..addPath(band, Offset.zero)
                ..addPath(cups, Offset.zero),
            );

    // 54. Download Offline
    case VynIconId.download:
      final path = Path()
        ..moveTo(12.0, 4.8)
        ..lineTo(12.0, 14.8)
        ..moveTo(7.8, 10.8)
        ..lineTo(12.0, 15.0)
        ..lineTo(16.2, 10.8)
        ..moveTo(4.6, 15.6)
        ..lineTo(4.6, 17.6)
        ..quadraticBezierTo(4.6, 19.4, 6.4, 19.4)
        ..lineTo(17.6, 19.4)
        ..quadraticBezierTo(19.4, 19.4, 19.4, 17.6)
        ..lineTo(19.4, 15.6);
      return VynIconGeometry(strokePath: path);

    // 55. Folder Open (Local Library — aligned & closed front fill)
    case VynIconId.folderOpen:
      final back = Path()
        ..moveTo(4.2, 18.6)
        ..lineTo(4.2, 7.2)
        ..quadraticBezierTo(4.2, 5.6, 5.8, 5.6)
        ..lineTo(9.4, 5.6)
        ..lineTo(11.2, 7.8)
        ..lineTo(17.6, 7.8)
        ..quadraticBezierTo(19.0, 7.8, 19.0, 9.2)
        ..lineTo(19.0, 10.8);
      final front = Path()
        ..moveTo(4.2, 18.6)
        ..lineTo(6.4, 11.8)
        ..quadraticBezierTo(6.8, 10.8, 8.0, 10.8)
        ..lineTo(19.4, 10.8)
        ..quadraticBezierTo(20.4, 10.8, 20.1, 11.9)
        ..lineTo(18.4, 17.6)
        ..quadraticBezierTo(18.1, 18.6, 16.9, 18.6)
        ..close();
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(back, Offset.zero)
          ..addPath(front, Offset.zero),
        secondaryFillPath: isActive ? front : null,
      );

    default:
      return null;
  }
}

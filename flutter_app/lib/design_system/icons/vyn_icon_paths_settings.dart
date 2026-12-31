import 'dart:ui';

import 'vyn_icon_data.dart';
import 'vyn_icon_id.dart';

/// Hand-crafted original Vyn vector glyphs (24×24 optical grid):
/// All 10 Settings supplement icons (`docs/migration/ICON_INVENTORY.md`).
VynIconGeometry? buildSettingsGeometry(VynIconId id, VynIconVariant variant) {
  final isActive =
      variant == VynIconVariant.filled || variant == VynIconVariant.selected;

  switch (id) {
    // 56. Audio / Equalizer Sliders
    case VynIconId.settingsSliders:
      final tracks = Path()
        ..moveTo(6.4, 4.6)
        ..lineTo(6.4, 19.4)
        ..moveTo(12.0, 4.6)
        ..lineTo(12.0, 19.4)
        ..moveTo(17.6, 4.6)
        ..lineTo(17.6, 19.4);
      final knobs = Path()
        ..addOval(Rect.fromCircle(center: const Offset(6.4, 9.2), radius: 1.9))
        ..addOval(Rect.fromCircle(center: const Offset(12.0, 14.8), radius: 1.9))
        ..addOval(Rect.fromCircle(center: const Offset(17.6, 8.6), radius: 1.9));
      return VynIconGeometry(
        strokePath: tracks,
        fillPath: knobs,
        strokeWeightMultiplier: isActive ? 1.1 : 1.0,
      );

    // 57. Video / Clapperboard
    case VynIconId.settingsClapperboard:
      final box = Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(3.8, 5.2, 20.2, 19.0),
            const Radius.circular(2.4),
          ),
        );
      final bars = Path()
        ..moveTo(3.8, 9.8)
        ..lineTo(20.2, 9.8)
        ..moveTo(8.6, 5.2)
        ..lineTo(6.8, 9.8)
        ..moveTo(13.8, 5.2)
        ..lineTo(12.0, 9.8)
        ..moveTo(18.2, 5.2)
        ..lineTo(16.8, 9.8);
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(box, Offset.zero)
          ..addPath(bars, Offset.zero),
        secondaryFillPath: isActive ? box : null,
      );

    // 58. Privacy Shield
    case VynIconId.settingsShield:
      final shield = Path()
        ..moveTo(12.0, 3.8)
        ..lineTo(19.0, 6.6)
        ..lineTo(19.0, 12.0)
        ..cubicTo(19.0, 16.0, 15.8, 18.8, 12.0, 20.2)
        ..cubicTo(8.2, 18.8, 5.0, 16.0, 5.0, 12.0)
        ..lineTo(5.0, 6.6)
        ..close();
      return isActive
          ? VynIconGeometry(fillPath: shield)
          : VynIconGeometry(strokePath: shield);

    // 59. Theme Palette
    case VynIconId.settingsPalette:
      final body = Path()
        ..moveTo(12.0, 3.8)
        ..cubicTo(16.8, 3.8, 20.2, 7.2, 20.2, 11.4)
        ..cubicTo(20.2, 14.0, 18.4, 15.4, 16.2, 15.4)
        ..lineTo(14.6, 15.4)
        ..cubicTo(13.4, 15.4, 12.8, 16.2, 13.4, 17.4)
        ..cubicTo(14.0, 18.6, 13.2, 20.2, 11.4, 20.2)
        ..cubicTo(6.8, 20.2, 3.8, 16.6, 3.8, 12.0)
        ..cubicTo(3.8, 7.4, 7.4, 3.8, 12.0, 3.8)
        ..close();
      final dots = Path()
        ..addOval(Rect.fromCircle(center: const Offset(8.4, 9.6), radius: 1.15))
        ..addOval(Rect.fromCircle(center: const Offset(12.2, 7.6), radius: 1.15))
        ..addOval(Rect.fromCircle(center: const Offset(15.8, 9.8), radius: 1.15))
        ..addOval(Rect.fromCircle(center: const Offset(8.2, 14.0), radius: 1.15));
      return VynIconGeometry(
        strokePath: body,
        fillPath: dots,
        secondaryFillPath: isActive ? body : null,
      );

    // 60. Appearance Paintbrush (joined & closed bristle silhouette)
    case VynIconId.settingsPaintbrush:
      final handle = Path()
        ..moveTo(18.6, 4.4)
        ..lineTo(10.8, 12.4)
        ..lineTo(12.4, 14.0)
        ..lineTo(20.0, 5.8)
        ..close();
      final bristle = Path()
        ..moveTo(10.8, 12.4)
        ..cubicTo(8.2, 12.4, 6.6, 14.2, 6.4, 16.2)
        ..cubicTo(6.2, 17.6, 5.2, 18.4, 4.2, 18.8)
        ..cubicTo(6.0, 19.8, 8.8, 19.6, 10.8, 18.0)
        ..cubicTo(12.0, 17.0, 12.6, 15.6, 12.4, 14.0)
        ..close();
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(handle, Offset.zero)
          ..addPath(bristle, Offset.zero),
        secondaryFillPath: isActive ? bristle : null,
      );

    // 61. Artwork Image
    case VynIconId.settingsImage:
      final frame = Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(4.0, 4.4, 20.0, 19.6),
            const Radius.circular(2.6),
          ),
        );
      final ridge = Path()
        ..moveTo(4.4, 16.2)
        ..lineTo(9.4, 11.4)
        ..lineTo(13.6, 15.2)
        ..lineTo(16.2, 12.8)
        ..lineTo(19.6, 16.0);
      final sun = Path()
        ..addOval(Rect.fromCircle(center: const Offset(15.6, 8.6), radius: 1.4));
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(frame, Offset.zero)
          ..addPath(ridge, Offset.zero),
        fillPath: sun,
        secondaryFillPath: isActive ? frame : null,
      );

    // 62. Integrations Gamepad
    case VynIconId.settingsGamepad:
      final shell = Path()
        ..moveTo(7.4, 7.6)
        ..lineTo(16.6, 7.6)
        ..cubicTo(19.2, 7.6, 20.4, 9.8, 20.4, 13.0)
        ..cubicTo(20.4, 15.6, 19.0, 17.2, 17.2, 17.2)
        ..cubicTo(15.8, 17.2, 14.8, 16.0, 14.2, 14.8)
        ..lineTo(9.8, 14.8)
        ..cubicTo(9.2, 16.0, 8.2, 17.2, 6.8, 17.2)
        ..cubicTo(5.0, 17.2, 3.6, 15.6, 3.6, 13.0)
        ..cubicTo(3.6, 9.8, 4.8, 7.6, 7.4, 7.6)
        ..close();
      final dpad = Path()
        ..moveTo(6.6, 11.6)
        ..lineTo(9.8, 11.6)
        ..moveTo(8.2, 10.0)
        ..lineTo(8.2, 13.2);
      final buttons = Path()
        ..addOval(Rect.fromCircle(center: const Offset(15.2, 12.2), radius: 0.95))
        ..addOval(Rect.fromCircle(center: const Offset(17.4, 10.8), radius: 0.95));
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(shell, Offset.zero)
          ..addPath(dpad, Offset.zero),
        fillPath: buttons,
        secondaryFillPath: isActive ? shell : null,
      );

    // 63. Shortcuts Keyboard
    case VynIconId.settingsKeyboard:
      final board = Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(3.4, 6.2, 20.6, 17.8),
            const Radius.circular(2.4),
          ),
        );
      final keys = Path()
        ..moveTo(6.4, 9.8)
        ..lineTo(7.4, 9.8)
        ..moveTo(10.2, 9.8)
        ..lineTo(11.2, 9.8)
        ..moveTo(14.0, 9.8)
        ..lineTo(15.0, 9.8)
        ..moveTo(17.0, 9.8)
        ..lineTo(17.8, 9.8)
        ..moveTo(7.6, 14.2)
        ..lineTo(16.4, 14.2);
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(board, Offset.zero)
          ..addPath(keys, Offset.zero),
        secondaryFillPath: isActive ? board : null,
      );

    // 64. Diagnostics Wrench
    case VynIconId.settingsWrench:
      final wrench = Path()
        ..moveTo(15.2, 5.2)
        ..cubicTo(13.2, 6.0, 12.4, 8.2, 13.0, 10.0)
        ..lineTo(6.0, 17.0)
        ..cubicTo(4.8, 18.2, 5.8, 19.8, 7.0, 18.6)
        ..lineTo(14.0, 11.6)
        ..cubicTo(15.8, 12.2, 18.0, 11.2, 18.8, 9.0)
        ..lineTo(16.4, 9.2)
        ..lineTo(15.0, 7.8)
        ..close();
      return isActive
          ? VynIconGeometry(fillPath: wrench)
          : VynIconGeometry(strokePath: wrench);

    // 65. About / Info
    case VynIconId.settingsInfo:
      final ring = Path()
        ..addOval(Rect.fromCircle(center: const Offset(12.0, 12.0), radius: 8.6));
      final stem = Path()
        ..moveTo(12.0, 11.2)
        ..lineTo(12.0, 16.4);
      final dot = Path()
        ..addOval(Rect.fromCircle(center: const Offset(12.0, 8.0), radius: 1.1));
      return VynIconGeometry(
        strokePath: Path()
          ..addPath(ring, Offset.zero)
          ..addPath(stem, Offset.zero),
        fillPath: dot,
        secondaryFillPath: isActive ? ring : null,
      );

    default:
      return null;
  }
}

import 'package:flutter/widgets.dart';

import '../icons/vyn_icon.dart';
import '../icons/vyn_icon_id.dart';
import '../theme/vyn_theme_data.dart';

/// Widgets-only network artwork renderer with memory cache sizing and graceful
/// gradient fallback when offline or when no `artworkUrl` is supplied.
///
/// Zero `material.dart`/`cupertino.dart` imports; respects `VynThemeData`.
class VynArtworkImage extends StatelessWidget {
  const VynArtworkImage({
    super.key,
    required this.accentArgb,
    this.artworkUrl,
    this.width,
    this.height,
    this.borderRadius = 12.0,
    this.fallbackIcon = VynIconId.music,
    this.fallbackIconSize = 24.0,
    this.fit = BoxFit.cover,
  });

  final int accentArgb;
  final String? artworkUrl;
  final double? width;
  final double? height;
  final double borderRadius;
  final VynIconId fallbackIcon;
  final double fallbackIconSize;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final theme = VynTheme.of(context);
    final seed = Color(accentArgb);
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            seed.withValues(alpha: theme.highContrast ? 0.95 : 0.85),
            theme.colors.surfaceElevated,
          ],
        ),
      ),
      child: Center(
        child: VynIcon.id(
          fallbackIcon,
          size: fallbackIconSize,
          color: theme.colors.onAccent,
          excludeFromSemantics: true,
        ),
      ),
    );

    final url = artworkUrl?.trim();
    final hasNetworkUrl =
        url != null &&
        (url.startsWith('https://') || url.startsWith('http://'));

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheW = width != null && width!.isFinite
        ? (width! * dpr).round().clamp(64, 1024)
        : null;
    final cacheH = height != null && height!.isFinite
        ? (height! * dpr).round().clamp(64, 1024)
        : null;

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        width: width,
        height: height,
        child: hasNetworkUrl
            ? Image.network(
                url,
                fit: fit,
                cacheWidth: cacheW,
                cacheHeight: cacheH,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                  if (wasSynchronouslyLoaded || frame != null) return child;
                  return fallback;
                },
                errorBuilder: (_, _, _) => fallback,
              )
            : fallback,
      ),
    );
  }
}

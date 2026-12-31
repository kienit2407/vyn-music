import 'dart:collection';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'vyn_color_tokens.dart';

enum VynBgMode { kawarp, coverStatic, accentGradient, solid, coverFullbleed }

enum VynPageBgMode { same, staticCover, accent, solid }

enum VynSidebarStyle { glass, transparent, solid, floating }

enum VynNavStyle { pill, accent, bar, text, inverse }

enum VynChipStyle { pill, outline, accent, tonal, ghost }

enum VynPlayerBarStyle { docked, floating }

enum VynPlayButtonStyle { disc, bare, ghost, accent }

/// Three-component backdrop filter parameters (`[blurPx, saturation, contrast]`).
@immutable
class VynGlassSlot {
  const VynGlassSlot({
    required this.blurPx,
    required this.saturation,
    required this.contrast,
  });

  final double blurPx;
  final double saturation;
  final double contrast;

  static VynGlassSlot? tryFromJson(Object? raw) {
    if (raw is! List || raw.length < 3) return null;
    final blur = _safeDouble(raw[0], 0.0, min: 0.0, max: 120.0);
    final sat = _safeDouble(raw[1], 1.0, min: 0.0, max: 5.0);
    final con = _safeDouble(raw[2], 1.0, min: 0.0, max: 5.0);
    return VynGlassSlot(blurPx: blur, saturation: sat, contrast: con);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynGlassSlot &&
          other.blurPx == blurPx &&
          other.saturation == saturation &&
          other.contrast == contrast;

  @override
  int get hashCode => Object.hash(blurPx, saturation, contrast);
}

/// Complete 13-slot backdrop filter config matching `src/preset.rs::GlassLook`.
@immutable
class VynGlassConfig {
  const VynGlassConfig({
    this.topBar,
    this.bar,
    this.menu,
    this.searchDrop,
    this.toast,
    this.dialog,
    this.cardPlay,
    this.titleCard,
    this.tabs,
    this.switchSlot,
    this.resume,
    this.instrumental,
    this.search,
  });

  final VynGlassSlot? topBar;
  final VynGlassSlot? bar;
  final VynGlassSlot? menu;
  final VynGlassSlot? searchDrop;
  final VynGlassSlot? toast;
  final VynGlassSlot? dialog;
  final VynGlassSlot? cardPlay;
  final VynGlassSlot? titleCard;
  final VynGlassSlot? tabs;
  final VynGlassSlot? switchSlot;
  final VynGlassSlot? resume;
  final VynGlassSlot? instrumental;
  final VynGlassSlot? search;

  factory VynGlassConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const VynGlassConfig();
    return VynGlassConfig(
      topBar: VynGlassSlot.tryFromJson(json['top_bar']),
      bar: VynGlassSlot.tryFromJson(json['bar']),
      menu: VynGlassSlot.tryFromJson(json['menu']),
      searchDrop: VynGlassSlot.tryFromJson(json['search_drop']),
      toast: VynGlassSlot.tryFromJson(json['toast']),
      dialog: VynGlassSlot.tryFromJson(json['dialog']),
      cardPlay: VynGlassSlot.tryFromJson(json['card_play']),
      titleCard: VynGlassSlot.tryFromJson(json['title_card']),
      tabs: VynGlassSlot.tryFromJson(json['tabs']),
      switchSlot: VynGlassSlot.tryFromJson(json['switch']),
      resume: VynGlassSlot.tryFromJson(json['resume']),
      instrumental: VynGlassSlot.tryFromJson(json['instrumental']),
      search: VynGlassSlot.tryFromJson(json['search']),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynGlassConfig &&
          other.topBar == topBar &&
          other.bar == bar &&
          other.menu == menu &&
          other.searchDrop == searchDrop &&
          other.toast == toast &&
          other.dialog == dialog &&
          other.cardPlay == cardPlay &&
          other.titleCard == titleCard &&
          other.tabs == tabs &&
          other.switchSlot == switchSlot &&
          other.resume == resume &&
          other.instrumental == instrumental &&
          other.search == search;

  @override
  int get hashCode => Object.hash(
    topBar,
    bar,
    menu,
    searchDrop,
    toast,
    dialog,
    cardPlay,
    titleCard,
    tabs,
    switchSlot,
    resume,
    instrumental,
    search,
  );
}

/// Preserves user/community theme vector icon metadata for safe import/export
/// round-tripping. Per `MIGRATION_PLAN.md` §5.2 & `ICON_INVENTORY.md`, these
/// overrides are validated and preserved in data, NEVER used to replace Vyn's
/// original first-party control icons.
@immutable
class VynVectorIconOverride {
  const VynVectorIconOverride({
    required this.viewWidth,
    required this.viewHeight,
    required this.pathData,
    this.originX = 0.0,
    this.originY = 0.0,
    this.flip = false,
    this.stroke = 0.0,
  });

  static const int maxSafePathLength = 32768;

  final double viewWidth;
  final double viewHeight;
  final double originX;
  final double originY;
  final String pathData;
  final bool flip;
  final double stroke;

  bool get isSafe =>
      viewWidth.isFinite &&
      viewHeight.isFinite &&
      viewWidth > 0 &&
      viewWidth <= 4096.0 &&
      viewHeight > 0 &&
      viewHeight <= 4096.0 &&
      pathData.isNotEmpty &&
      pathData.length <= maxSafePathLength;

  static VynVectorIconOverride? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final view = raw['view'];
    final d = raw['d'];
    if (view is! List || view.length < 2 || d is! String) return null;

    // Validate positive finite view dimensions strictly before constructing.
    final rawW = view[0];
    final rawH = view[1];
    if (rawW is! num || rawH is! num || !rawW.isFinite || !rawH.isFinite) {
      return null;
    }
    final w = rawW.toDouble();
    final h = rawH.toDouble();
    if (w <= 0 || w > 4096.0 || h <= 0 || h > 4096.0) {
      return null;
    }

    final origin = raw['origin'];
    final ox = origin is List && origin.length >= 2
        ? _safeDouble(origin[0], 0.0, min: -1024, max: 1024)
        : 0.0;
    final oy = origin is List && origin.length >= 2
        ? _safeDouble(origin[1], 0.0, min: -1024, max: 1024)
        : 0.0;
    final parsed = VynVectorIconOverride(
      viewWidth: w,
      viewHeight: h,
      originX: ox,
      originY: oy,
      pathData: d,
      flip: raw['flip'] == true,
      stroke: _safeDouble(raw['stroke'], 0.0, min: 0.0, max: 64.0),
    );
    return parsed.isSafe ? parsed : null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynVectorIconOverride &&
          other.viewWidth == viewWidth &&
          other.viewHeight == viewHeight &&
          other.originX == originX &&
          other.originY == originY &&
          other.pathData == pathData &&
          other.flip == flip &&
          other.stroke == stroke;

  @override
  int get hashCode =>
      Object.hash(viewWidth, viewHeight, originX, originY, pathData, flip, stroke);
}

@immutable
class VynBackgroundSpec {
  const VynBackgroundSpec({
    this.mode = VynBgMode.coverStatic,
    this.solid = '#030303',
    this.solidLight = '',
    this.npDim = 0.25,
    this.pageDim = 0.5,
    this.scrim = 0.0,
    this.blurPasses = 6,
    this.crossfadeSecs = 1.4,
  });

  final VynBgMode mode;
  final String solid;
  final String solidLight;
  final double npDim;
  final double pageDim;
  final double scrim;
  final int blurPasses;
  final double crossfadeSecs;

  factory VynBackgroundSpec.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const VynBackgroundSpec();
    return VynBackgroundSpec(
      mode: switch (json['mode']) {
        'kawarp' => VynBgMode.kawarp,
        'accent_gradient' => VynBgMode.accentGradient,
        'solid' => VynBgMode.solid,
        'cover_fullbleed' => VynBgMode.coverFullbleed,
        _ => VynBgMode.coverStatic,
      },
      solid: _safeString(json['solid'], '#030303'),
      solidLight: _safeString(json['solid_light'], ''),
      npDim: _safeDouble(json['np_dim'], 0.25, min: 0.0, max: 1.0),
      pageDim: _safeDouble(json['page_dim'], 0.5, min: 0.0, max: 1.0),
      scrim: _safeDouble(json['scrim'], 0.0, min: 0.0, max: 1.0),
      blurPasses: _safeInt(json['blur_passes'], 6, min: 0, max: 32),
      crossfadeSecs: _safeDouble(
        json['crossfade_secs'],
        1.4,
        min: 0.0,
        max: 10.0,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynBackgroundSpec &&
          other.mode == mode &&
          other.solid == solid &&
          other.solidLight == solidLight &&
          other.npDim == npDim &&
          other.pageDim == pageDim &&
          other.scrim == scrim &&
          other.blurPasses == blurPasses &&
          other.crossfadeSecs == crossfadeSecs;

  @override
  int get hashCode => Object.hash(
    mode,
    solid,
    solidLight,
    npDim,
    pageDim,
    scrim,
    blurPasses,
    crossfadeSecs,
  );
}

@immutable
class VynChromeSpec {
  const VynChromeSpec({
    this.glass = 1.0,
    this.radius = 18.0,
    this.playerBar = VynPlayerBarStyle.docked,
    this.barHeight = 72.0,
    this.barRadius = 18.0,
    this.barColor = '',
    this.progressPx = 3.0,
    this.progressColor = 'accent',
    this.playButton = VynPlayButtonStyle.disc,
    this.iconScale = 1.0,
    this.iconAlpha = 1.0,
  });

  final double glass;
  final double radius;
  final VynPlayerBarStyle playerBar;
  final double barHeight;
  final double barRadius;
  final String barColor;
  final double progressPx;
  final String progressColor;
  final VynPlayButtonStyle playButton;
  final double iconScale;
  final double iconAlpha;

  factory VynChromeSpec.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const VynChromeSpec();
    return VynChromeSpec(
      glass: _safeDouble(json['glass'], 1.0, min: 0.0, max: 2.0),
      radius: _safeDouble(json['radius'], 18.0, min: 0.0, max: 64.0),
      playerBar: json['player_bar'] == 'floating'
          ? VynPlayerBarStyle.floating
          : VynPlayerBarStyle.docked,
      barHeight: _safeDouble(json['bar_height'], 72.0, min: 48.0, max: 120.0),
      barRadius: _safeDouble(json['bar_radius'], 18.0, min: 0.0, max: 64.0),
      barColor: _safeString(json['bar_color'], ''),
      progressPx: _safeDouble(json['progress_px'], 3.0, min: 1.0, max: 16.0),
      progressColor: _safeString(json['progress_color'], 'accent'),
      playButton: switch (json['play_button']) {
        'bare' => VynPlayButtonStyle.bare,
        'ghost' => VynPlayButtonStyle.ghost,
        'accent' => VynPlayButtonStyle.accent,
        _ => VynPlayButtonStyle.disc,
      },
      iconScale: _safeDouble(json['icon_scale'], 1.0, min: 0.75, max: 1.5),
      iconAlpha: _safeDouble(json['icon_alpha'], 1.0, min: 0.5, max: 1.0),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynChromeSpec &&
          other.glass == glass &&
          other.radius == radius &&
          other.playerBar == playerBar &&
          other.barHeight == barHeight &&
          other.barRadius == barRadius &&
          other.barColor == barColor &&
          other.progressPx == progressPx &&
          other.progressColor == progressColor &&
          other.playButton == playButton &&
          other.iconScale == iconScale &&
          other.iconAlpha == iconAlpha;

  @override
  int get hashCode => Object.hash(
    glass,
    radius,
    playerBar,
    barHeight,
    barRadius,
    barColor,
    progressPx,
    progressColor,
    playButton,
    iconScale,
    iconAlpha,
  );
}

@immutable
class VynControlsSpec {
  const VynControlsSpec({
    this.idleAlpha = 1.0,
    this.pressScale = 0.9,
    this.spring = false,
    this.focusColor,
  });

  final double idleAlpha;
  final double pressScale;
  final bool spring;
  final String? focusColor;

  factory VynControlsSpec.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const VynControlsSpec();
    final focus = json['focus'];
    final focusColor = focus is Map ? _safeNullableString(focus['color']) : null;
    return VynControlsSpec(
      idleAlpha: _safeDouble(json['idle_alpha'], 1.0, min: 0.5, max: 1.0),
      pressScale: _safeDouble(json['press_scale'], 0.9, min: 0.85, max: 1.0),
      spring: json['spring'] == true,
      focusColor: focusColor,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynControlsSpec &&
          other.idleAlpha == idleAlpha &&
          other.pressScale == pressScale &&
          other.spring == spring &&
          other.focusColor == focusColor;

  @override
  int get hashCode => Object.hash(idleAlpha, pressScale, spring, focusColor);
}

@immutable
class VynCoverSpec {
  const VynCoverSpec({
    this.radius = 3.0,
    this.shadow = 0.0,
    this.shadowBlur = 60.0,
  });

  final double radius;
  final double shadow;
  final double shadowBlur;

  factory VynCoverSpec.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const VynCoverSpec();
    return VynCoverSpec(
      radius: _safeDouble(json['radius'], 3.0, min: 0.0, max: 64.0),
      shadow: _safeDouble(json['shadow'], 0.0, min: 0.0, max: 1.0),
      shadowBlur: _safeDouble(json['shadow_blur'], 60.0, min: 0.0, max: 120.0),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynCoverSpec &&
          other.radius == radius &&
          other.shadow == shadow &&
          other.shadowBlur == shadowBlur;

  @override
  int get hashCode => Object.hash(radius, shadow, shadowBlur);
}

@immutable
class VynAppLookSpec {
  const VynAppLookSpec({
    this.font = 'inter',
    this.pageBg = VynPageBgMode.solid,
    this.sidebar = VynSidebarStyle.transparent,
    this.sidebarAlpha = 0.28,
    this.barAlpha = 1.0,
    this.barBorder = false,
    this.nav = VynNavStyle.pill,
    this.chip = VynChipStyle.pill,
    this.chipRadius,
    this.cardRadius = 3.0,
    this.thumbRadius = 2.0,
    this.panelRadius = 8.0,
    this.menuRadius,
    this.menuColor = '',
    this.textColor = '',
    this.textDim = '#aaaaaa',
    this.searchRadius = 8.0,
    this.accentControls = false,
    this.allBold = false,
    this.tabularDigits = false,
    this.squircle = false,
    this.uiFadeSecs,
    this.glass = const VynGlassConfig(),
    this.controls = const VynControlsSpec(),
    this.iconOverrides = const {},
  });

  final String font;
  final VynPageBgMode pageBg;
  final VynSidebarStyle sidebar;
  final double sidebarAlpha;
  final double barAlpha;
  final bool barBorder;
  final VynNavStyle nav;
  final VynChipStyle chip;
  final double? chipRadius;
  final double cardRadius;
  final double thumbRadius;
  final double panelRadius;
  final double? menuRadius;
  final String menuColor;
  final String textColor;
  final String textDim;
  final double searchRadius;
  final bool accentControls;
  final bool allBold;
  final bool tabularDigits;
  final bool squircle;
  final double? uiFadeSecs;
  final VynGlassConfig glass;
  final VynControlsSpec controls;
  final Map<String, VynVectorIconOverride> iconOverrides;

  factory VynAppLookSpec.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const VynAppLookSpec();

    final rawIcons = json['icons'];
    final iconOverrides = <String, VynVectorIconOverride>{};
    if (rawIcons is Map) {
      for (final entry in rawIcons.entries) {
        if (entry.key is String) {
          final parsed = VynVectorIconOverride.tryFromJson(entry.value);
          if (parsed != null) {
            iconOverrides[entry.key as String] = parsed;
          }
        }
      }
    }

    return VynAppLookSpec(
      font: _safeString(json['font'], 'inter'),
      pageBg: switch (json['page_bg']) {
        'same' => VynPageBgMode.same,
        'static' => VynPageBgMode.staticCover,
        'accent' => VynPageBgMode.accent,
        _ => VynPageBgMode.solid,
      },
      sidebar: switch (json['sidebar']) {
        'glass' => VynSidebarStyle.glass,
        'solid' => VynSidebarStyle.solid,
        'floating' => VynSidebarStyle.floating,
        _ => VynSidebarStyle.transparent,
      },
      sidebarAlpha: _safeDouble(json['sidebar_alpha'], 0.28, min: 0.0, max: 1.0),
      barAlpha: _safeDouble(json['bar_alpha'], 1.0, min: 0.0, max: 1.0),
      barBorder: json['bar_border'] == true,
      nav: switch (json['nav']) {
        'accent' => VynNavStyle.accent,
        'bar' => VynNavStyle.bar,
        'text' => VynNavStyle.text,
        'inverse' => VynNavStyle.inverse,
        _ => VynNavStyle.pill,
      },
      chip: switch (json['chip']) {
        'outline' => VynChipStyle.outline,
        'accent' => VynChipStyle.accent,
        'tonal' => VynChipStyle.tonal,
        'ghost' => VynChipStyle.ghost,
        _ => VynChipStyle.pill,
      },
      chipRadius: _safeNullableDouble(json['chip_radius'], min: 0.0, max: 48.0),
      cardRadius: _safeDouble(json['card_radius'], 3.0, min: 0.0, max: 48.0),
      thumbRadius: _safeDouble(json['thumb_radius'], 2.0, min: 0.0, max: 48.0),
      panelRadius: _safeDouble(json['panel_radius'], 8.0, min: 0.0, max: 48.0),
      menuRadius: _safeNullableDouble(json['menu_radius'], min: 0.0, max: 48.0),
      menuColor: _safeString(json['menu_color'], ''),
      textColor: _safeString(json['text_color'], ''),
      textDim: _safeString(json['text_dim'], '#aaaaaa'),
      searchRadius: _safeDouble(json['search_radius'], 8.0, min: 0.0, max: 100.0),
      accentControls: json['accent_controls'] == true,
      allBold: json['all_bold'] == true,
      tabularDigits: json['tabular_digits'] == true,
      squircle: json['squircle'] == true,
      uiFadeSecs: _safeNullableDouble(json['ui_fade_secs'], min: 0.05, max: 2.0),
      glass: VynGlassConfig.fromJson(_asMap(json['glass'])),
      controls: VynControlsSpec.fromJson(_asMap(json['controls'])),
      iconOverrides: UnmodifiableMapView(iconOverrides),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynAppLookSpec &&
          other.font == font &&
          other.pageBg == pageBg &&
          other.sidebar == sidebar &&
          other.sidebarAlpha == sidebarAlpha &&
          other.barAlpha == barAlpha &&
          other.barBorder == barBorder &&
          other.nav == nav &&
          other.chip == chip &&
          other.chipRadius == chipRadius &&
          other.cardRadius == cardRadius &&
          other.thumbRadius == thumbRadius &&
          other.panelRadius == panelRadius &&
          other.menuRadius == menuRadius &&
          other.menuColor == menuColor &&
          other.textColor == textColor &&
          other.textDim == textDim &&
          other.searchRadius == searchRadius &&
          other.accentControls == accentControls &&
          other.allBold == allBold &&
          other.tabularDigits == tabularDigits &&
          other.squircle == squircle &&
          other.uiFadeSecs == uiFadeSecs &&
          other.glass == glass &&
          other.controls == controls &&
          mapEquals(other.iconOverrides, iconOverrides);

  @override
  int get hashCode => Object.hashAll([
    font,
    pageBg,
    sidebar,
    sidebarAlpha,
    barAlpha,
    barBorder,
    nav,
    chip,
    chipRadius,
    cardRadius,
    thumbRadius,
    panelRadius,
    menuRadius,
    menuColor,
    textColor,
    textDim,
    searchRadius,
    accentControls,
    allBold,
    tabularDigits,
    squircle,
    uiFadeSecs,
    glass,
    controls,
    Object.hashAllUnordered(
      iconOverrides.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  ]);
}

/// Complete typed representation of a Vyn theme preset (`assets/themes/presets/<id>.json`).
///
/// Preserves the exact parsed [rawJson] payload so lossless theme export/import
/// never strips community or future fields (`MIGRATION_PLAN.md` §5.1–5.2).
@immutable
class VynThemePreset {
  const VynThemePreset({
    required this.id,
    required this.name,
    required this.creators,
    required this.blurb,
    required this.source,
    required this.accent,
    required this.background,
    required this.chrome,
    required this.app,
    required this.cover,
    required this.rawJson,
  });

  final String id;
  final String name;
  final List<String> creators;
  final String blurb;
  final String source;
  final String accent;
  final VynBackgroundSpec background;
  final VynChromeSpec chrome;
  final VynAppLookSpec app;
  final VynCoverSpec cover;
  final Map<String, dynamic> rawJson;

  /// Resolves the theme accent color using [artworkAccent] when the preset specifies
  /// `"cover"` or `"system"`, or falls back to the preset's fixed `#rrggbb`.
  Color resolveAccent(Color artworkAccent) {
    final normalized = accent.trim().toLowerCase();
    if (normalized == 'cover' || normalized == 'system') {
      return artworkAccent;
    }
    return VynContrastUtils.parseHex(normalized) ?? artworkAccent;
  }

  /// Lossless JSON export preserving every original preset field untouched.
  String toExportJson() => jsonEncode(rawJson);

  /// Built-in default `ytm-rs` preset matching `assets/themes/presets/ytm-rs.json`
  /// synchronously before async asset loading finishes.
  static final VynThemePreset fallbackDefault = VynThemePreset.fromJson(
    const <String, dynamic>{
      'id': 'ytm-rs',
      'name': 'ytm-rs',
      'creators': ['ytm-rs'],
      'blurb':
          "The app's own look: animated album-art background, left-aligned karaoke lyrics.",
      'source': 'ytm-rs',
      'accent': 'cover',
      'background': <String, dynamic>{
        'mode': 'kawarp',
        'solid': '#0c0a0e',
        'np_dim': 0.85,
        'scrim': 0.3,
      },
      'lyrics': <String, dynamic>{
        'rem': 16,
        'opacity_transition': <String, dynamic>{'secs': 0.195},
        'blur_transition': <String, dynamic>{'secs': 0.35},
      },
      'cover': <String, dynamic>{
        'radius': 12,
        'shadow': 0.55,
        'shadow_blur': 60,
      },
      'now_playing': <String, dynamic>{
        'title_align': 'left',
        'title_px': 28,
        'artist_px': 17,
      },
      'chrome': <String, dynamic>{
        'bar_height': 86,
        'bar_radius': 18,
        'bar_margin': [14, 14],
      },
      'app': <String, dynamic>{
        'page_bg': 'same',
        'sidebar': 'glass',
        'bar_alpha': 0.55,
        'card_radius': 8,
        'thumb_radius': 5,
        'panel_radius': 14,
        'search_radius': 21,
        'text_dim': '#b2acba',
      },
    },
  );

  /// Safely parses a preset map. Never throws on missing/unknown fields.
  factory VynThemePreset.fromJson(
    Map<String, dynamic> json, {
    String? fallbackId,
  }) {
    final id = _safeString(json['id'], fallbackId ?? 'custom');
    final name = _safeString(json['name'], id);
    final rawCreators = json['creators'];
    final creators = rawCreators is List
        ? List<String>.unmodifiable(
            rawCreators.whereType<String>().where((c) => c.trim().isNotEmpty),
          )
        : const <String>[];

    return VynThemePreset(
      id: id,
      name: name,
      creators: creators,
      blurb: _safeString(json['blurb'], ''),
      source: _safeString(json['source'], ''),
      accent: _safeString(json['accent'], '#ff0033'),
      background: VynBackgroundSpec.fromJson(_asMap(json['background'])),
      chrome: VynChromeSpec.fromJson(_asMap(json['chrome'])),
      app: VynAppLookSpec.fromJson(_asMap(json['app'])),
      cover: VynCoverSpec.fromJson(_asMap(json['cover'])),
      rawJson: _freezeJsonMap(json),
    );
  }

  /// Safely parses a JSON string into a [VynThemePreset], returning `null` on invalid JSON.
  static VynThemePreset? tryParseJsonString(
    String source, {
    String? fallbackId,
  }) {
    try {
      final decoded = jsonDecode(source);
      if (decoded is! Map<String, dynamic>) return null;
      return VynThemePreset.fromJson(decoded, fallbackId: fallbackId);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VynThemePreset &&
          other.id == id &&
          other.name == name &&
          listEquals(other.creators, creators) &&
          other.blurb == blurb &&
          other.source == source &&
          other.accent == accent &&
          other.background == background &&
          other.chrome == chrome &&
          other.app == app &&
          other.cover == cover &&
          _deepJsonEquals(other.rawJson, rawJson);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    Object.hashAll(creators),
    blurb,
    source,
    accent,
    background,
    chrome,
    app,
    cover,
    _deepJsonHash(rawJson),
  );
}

bool _deepJsonEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key)) return false;
      if (!_deepJsonEquals(entry.value, b[entry.key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepJsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

int _deepJsonHash(Object? value) {
  if (value is Map) {
    return Object.hashAllUnordered(
      value.entries.map((e) => Object.hash(e.key, _deepJsonHash(e.value))),
    );
  }
  if (value is List) {
    return Object.hashAll(value.map(_deepJsonHash));
  }
  return value.hashCode;
}

Map<String, dynamic>? _asMap(Object? raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) {
    return raw.map((key, value) => MapEntry(key.toString(), value));
  }
  return null;
}

Map<String, dynamic> _freezeJsonMap(Map<String, dynamic> map) {
  final copy = <String, dynamic>{};
  for (final entry in map.entries) {
    copy[entry.key] = _freezeJsonValue(entry.value);
  }
  return UnmodifiableMapView(copy);
}

Object? _freezeJsonValue(Object? value) {
  if (value is Map<String, dynamic>) {
    return _freezeJsonMap(value);
  }
  if (value is Map) {
    return _freezeJsonMap(
      value.map((k, v) => MapEntry(k.toString(), v)),
    );
  }
  if (value is List) {
    return List<Object?>.unmodifiable(value.map(_freezeJsonValue));
  }
  return value;
}

String _safeString(Object? raw, String fallback) {
  if (raw is String && raw.isNotEmpty) return raw;
  return fallback;
}

String? _safeNullableString(Object? raw) {
  if (raw is String && raw.isNotEmpty) return raw;
  return null;
}

double _safeDouble(
  Object? raw,
  double fallback, {
  required double min,
  required double max,
}) {
  if (raw is num && raw.isFinite) {
    return raw.toDouble().clamp(min, max);
  }
  return fallback;
}

double? _safeNullableDouble(
  Object? raw, {
  required double min,
  required double max,
}) {
  if (raw is num && raw.isFinite) {
    return raw.toDouble().clamp(min, max);
  }
  return null;
}

int _safeInt(
  Object? raw,
  int fallback, {
  required int min,
  required int max,
}) {
  if (raw is num && raw.isFinite) {
    return raw.toInt().clamp(min, max);
  }
  return fallback;
}

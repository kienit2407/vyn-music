import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Quick visual style selector matching `aeri-mobile` 3 Looks (`Look.kt`),
/// layered cleanly over Vyn's 30 bundled JSON theme presets.
enum VynQuickLook {
  pureBlack('Pure Black', 'OLED black with album-art accent', 'oled'),
  materialYou('Material You', 'Dynamic surface palette & rounded cards', 'classic'),
  liquidGlass('Liquid Glass', 'Frosted glass chrome over ambient art', 'ytm-rs');

  const VynQuickLook(this.label, this.subtitle, this.defaultPresetId);
  final String label;
  final String subtitle;
  final String defaultPresetId;
}

/// Supported app UI languages (`aeri-mobile #132` — instant switch without restart).
class VynLanguageOption {
  const VynLanguageOption({required this.code, required this.nativeLabel});

  final String code;
  final String nativeLabel;

  static const List<VynLanguageOption> supported = <VynLanguageOption>[
    VynLanguageOption(code: 'system', nativeLabel: 'Follow system'),
    VynLanguageOption(code: 'en', nativeLabel: 'English'),
    VynLanguageOption(code: 'vi', nativeLabel: 'Tiếng Việt'),
    VynLanguageOption(code: 'ja', nativeLabel: '日本語'),
    VynLanguageOption(code: 'ko', nativeLabel: '한국어'),
    VynLanguageOption(code: 'zh', nativeLabel: '中文'),
    VynLanguageOption(code: 'es', nativeLabel: 'Español'),
    VynLanguageOption(code: 'fr', nativeLabel: 'Français'),
    VynLanguageOption(code: 'de', nativeLabel: 'Deutsch'),
    VynLanguageOption(code: 'pt-BR', nativeLabel: 'Português (Brasil)'),
    VynLanguageOption(code: 'id', nativeLabel: 'Bahasa Indonesia'),
  ];
}

/// Proxy protocol for `Settings › Advanced` (desktop `src/proxy.rs` parity).
enum VynProxyScheme {
  none('Off'),
  system('System proxy'),
  http('HTTP'),
  https('HTTPS'),
  socks5('SOCKS5');

  const VynProxyScheme(this.label);
  final String label;
}

/// User-configured Custom Audio Source (BYOS — `Settings › Playback › Sources`).
/// Ships empty by default; never includes third-party credentials or URLs.
class CustomAudioSourceEntity {
  const CustomAudioSourceEntity({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.enabled = true,
    this.allowForDownloads = false,
    this.qualityLabel = 'Lossless / Auto',
  });

  final String id;
  final String name;
  final String baseUrl;
  final bool enabled;
  final bool allowForDownloads;
  final String qualityLabel;
}

/// Unified opt-in state for merged Desktop + Mobile features.
/// All battery/network-sensitive flags default strictly to `false` (OFF).
class AdvancedUpstreamSettingsState {
  const AdvancedUpstreamSettingsState({
    this.quickLook = VynQuickLook.liquidGlass,
    this.appLanguageCode = 'system',
    this.showPodcastsTab = false,
    this.smartShuffleEnabled = false,
    this.prefetchNextTrack = true,
    this.hapticsEnabled = true,
    this.ambientTintEnabled = true,
    this.visualizerEnabled = false,
    this.animatedMotionBackdrop = false,
    this.animatedVideoCovers = false,
    this.animatedCoversWifiOnly = true,
    this.proxyScheme = VynProxyScheme.none,
    this.proxyHost = '',
    this.proxyPort = 0,
    this.vpnBackupStreamEnabled = false,
    this.customAudioSources = const <CustomAudioSourceEntity>[],
  });

  final VynQuickLook quickLook;
  final String appLanguageCode;
  final bool showPodcastsTab;
  final bool smartShuffleEnabled;
  final bool prefetchNextTrack;
  final bool hapticsEnabled;
  final bool ambientTintEnabled;
  final bool visualizerEnabled;
  final bool animatedMotionBackdrop;
  final bool animatedVideoCovers;
  final bool animatedCoversWifiOnly;
  final VynProxyScheme proxyScheme;
  final String proxyHost;
  final int proxyPort;
  final bool vpnBackupStreamEnabled;
  final List<CustomAudioSourceEntity> customAudioSources;

  String? get formattedProxyUrl {
    if (proxyScheme == VynProxyScheme.none ||
        proxyScheme == VynProxyScheme.system ||
        proxyHost.trim().isEmpty ||
        proxyPort <= 0 ||
        proxyPort > 65535) {
      return null;
    }
    return '${proxyScheme.name}://${proxyHost.trim()}:$proxyPort';
  }

  AdvancedUpstreamSettingsState copyWith({
    VynQuickLook? quickLook,
    String? appLanguageCode,
    bool? showPodcastsTab,
    bool? smartShuffleEnabled,
    bool? prefetchNextTrack,
    bool? hapticsEnabled,
    bool? ambientTintEnabled,
    bool? visualizerEnabled,
    bool? animatedMotionBackdrop,
    bool? animatedVideoCovers,
    bool? animatedCoversWifiOnly,
    VynProxyScheme? proxyScheme,
    String? proxyHost,
    int? proxyPort,
    bool? vpnBackupStreamEnabled,
    List<CustomAudioSourceEntity>? customAudioSources,
  }) {
    return AdvancedUpstreamSettingsState(
      quickLook: quickLook ?? this.quickLook,
      appLanguageCode: appLanguageCode ?? this.appLanguageCode,
      showPodcastsTab: showPodcastsTab ?? this.showPodcastsTab,
      smartShuffleEnabled: smartShuffleEnabled ?? this.smartShuffleEnabled,
      prefetchNextTrack: prefetchNextTrack ?? this.prefetchNextTrack,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
      ambientTintEnabled: ambientTintEnabled ?? this.ambientTintEnabled,
      visualizerEnabled: visualizerEnabled ?? this.visualizerEnabled,
      animatedMotionBackdrop:
          animatedMotionBackdrop ?? this.animatedMotionBackdrop,
      animatedVideoCovers: animatedVideoCovers ?? this.animatedVideoCovers,
      animatedCoversWifiOnly:
          animatedCoversWifiOnly ?? this.animatedCoversWifiOnly,
      proxyScheme: proxyScheme ?? this.proxyScheme,
      proxyHost: proxyHost ?? this.proxyHost,
      proxyPort: proxyPort ?? this.proxyPort,
      vpnBackupStreamEnabled:
          vpnBackupStreamEnabled ?? this.vpnBackupStreamEnabled,
      customAudioSources: customAudioSources ?? this.customAudioSources,
    );
  }
}

class AdvancedUpstreamSettingsController
    extends StateNotifier<AdvancedUpstreamSettingsState> {
  AdvancedUpstreamSettingsController()
    : super(const AdvancedUpstreamSettingsState());

  void setQuickLook(VynQuickLook look) =>
      state = state.copyWith(quickLook: look);

  void setLanguage(String code) =>
      state = state.copyWith(appLanguageCode: code);

  void setShowPodcastsTab(bool enabled) =>
      state = state.copyWith(showPodcastsTab: enabled);

  void setSmartShuffleEnabled(bool enabled) =>
      state = state.copyWith(smartShuffleEnabled: enabled);

  void setPrefetchNextTrack(bool enabled) =>
      state = state.copyWith(prefetchNextTrack: enabled);

  void setHapticsEnabled(bool enabled) =>
      state = state.copyWith(hapticsEnabled: enabled);

  void setAmbientTintEnabled(bool enabled) =>
      state = state.copyWith(ambientTintEnabled: enabled);

  void setVisualizerEnabled(bool enabled) =>
      state = state.copyWith(visualizerEnabled: enabled);

  void setAnimatedMotionBackdrop(bool enabled) =>
      state = state.copyWith(animatedMotionBackdrop: enabled);

  void setAnimatedVideoCovers(bool enabled) =>
      state = state.copyWith(animatedVideoCovers: enabled);

  void setAnimatedCoversWifiOnly(bool wifiOnly) =>
      state = state.copyWith(animatedCoversWifiOnly: wifiOnly);

  void configureProxy({
    required VynProxyScheme scheme,
    String host = '',
    int port = 0,
  }) {
    state = state.copyWith(
      proxyScheme: scheme,
      proxyHost: host.trim(),
      proxyPort: port.clamp(0, 65535),
    );
  }

  void setVpnBackupStreamEnabled(bool enabled) =>
      state = state.copyWith(vpnBackupStreamEnabled: enabled);

  /// Adds a validated BYOS audio source (`http://` or `https://` only).
  bool addCustomAudioSource({
    required String name,
    required String baseUrl,
    bool allowForDownloads = false,
  }) {
    final cleanName = name.trim();
    final cleanUrl = baseUrl.trim();
    final uri = Uri.tryParse(cleanUrl);
    if (cleanName.isEmpty ||
        uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      return false;
    }
    final next = <CustomAudioSourceEntity>[
      ...state.customAudioSources,
      CustomAudioSourceEntity(
        id: 'byos_${DateTime.now().microsecondsSinceEpoch}',
        name: cleanName,
        baseUrl: cleanUrl,
        allowForDownloads: allowForDownloads,
      ),
    ];
    state = state.copyWith(
      customAudioSources: List<CustomAudioSourceEntity>.unmodifiable(next),
    );
    return true;
  }

  void removeCustomAudioSource(String id) {
    state = state.copyWith(
      customAudioSources: List<CustomAudioSourceEntity>.unmodifiable(
        state.customAudioSources.where((s) => s.id != id),
      ),
    );
  }
}

final advancedUpstreamSettingsProvider =
    StateNotifierProvider<
      AdvancedUpstreamSettingsController,
      AdvancedUpstreamSettingsState
    >((ref) => AdvancedUpstreamSettingsController());

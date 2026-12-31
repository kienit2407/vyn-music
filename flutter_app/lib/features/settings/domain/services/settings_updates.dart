/// Pure-Dart update & sideload policy evaluator (`MIGRATION_PLAN.md` §11.1,
/// `FEATURE_PARITY.md` "Settings, updates and sideload", Phase 11 `[48]`).
///
/// Guarantees:
/// - Honest distribution channel label (Store vs Sideload).
/// - Strict ABI (`arm64-v8a`, `armeabi-v7a`, `ios-arm64`) and minimum OS
///   (`Android API 26`, `iOS 17.0`) compatibility validation.
/// - Stable vs pre-release filtering.
/// - Dismiss-once suppression for automatic checks while manual checks always
///   surface available updates.
/// - Hard downgrade block: a release older than the installed version/build
///   is ALWAYS blocked.
library;

/// Distribution channel of the installed app.
enum DistributionChannelKind {
  googlePlayStore('Store (Google Play)', isStore: true),
  appleAppStore('Store (App Store)', isStore: true),
  sideloadDirect('Sideload (Direct)', isStore: false);

  const DistributionChannelKind(this.label, {required this.isStore});

  final String label;
  final bool isStore;
}

/// Target release stability channel.
enum ReleaseChannelKind {
  stable('Stable'),
  preRelease('Pre-release');

  const ReleaseChannelKind(this.label);
  final String label;
}

/// Platform OS kind for update compatibility checks.
enum UpdatePlatformOs {
  android('Android'),
  ios('iOS');

  const UpdatePlatformOs(this.label);
  final String label;
}

/// Installed runtime environment evaluated against incoming release manifests.
class DeviceUpdateEnvironment {
  const DeviceUpdateEnvironment({
    this.currentVersion = '1.1.0',
    this.currentBuildNumber = 10100,
    this.distributionChannel = DistributionChannelKind.sideloadDirect,
    this.platformOs = UpdatePlatformOs.android,
    this.androidApiLevel = 26,
    this.iosVersion = '17.0',
    this.abi = 'arm64-v8a',
  });

  static const int minSupportedAndroidApi = 26;
  static const String minSupportedIosVersion = '17.0';
  static const List<String> supportedAndroidAbis = ['arm64-v8a', 'armeabi-v7a'];

  final String currentVersion;
  final int currentBuildNumber;
  final DistributionChannelKind distributionChannel;
  final UpdatePlatformOs platformOs;
  final int androidApiLevel;
  final String iosVersion;
  final String abi;

  String get abiAndMinOsSummary => switch (platformOs) {
    UpdatePlatformOs.android =>
      '$abi (supported: arm64-v8a, armeabi-v7a) · Android API $androidApiLevel '
          '(min API $minSupportedAndroidApi)',
    UpdatePlatformOs.ios =>
      '$abi · iOS $iosVersion (min iOS $minSupportedIosVersion)',
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DeviceUpdateEnvironment &&
          other.currentVersion == currentVersion &&
          other.currentBuildNumber == currentBuildNumber &&
          other.distributionChannel == distributionChannel &&
          other.platformOs == platformOs &&
          other.androidApiLevel == androidApiLevel &&
          other.iosVersion == iosVersion &&
          other.abi == abi;

  @override
  int get hashCode => Object.hash(
    currentVersion,
    currentBuildNumber,
    distributionChannel,
    platformOs,
    androidApiLevel,
    iosVersion,
    abi,
  );
}

/// Candidate release metadata returned by an authorized update feed.
class ReleaseCandidateEntity {
  const ReleaseCandidateEntity({
    required this.version,
    required this.buildNumber,
    required this.channel,
    required this.distributionChannel,
    required this.supportedAbis,
    this.minAndroidApi = DeviceUpdateEnvironment.minSupportedAndroidApi,
    this.minIosVersion = DeviceUpdateEnvironment.minSupportedIosVersion,
    this.releaseNotes = '',
  });

  final String version;
  final int buildNumber;
  final ReleaseChannelKind channel;
  final DistributionChannelKind distributionChannel;
  final List<String> supportedAbis;
  final int minAndroidApi;
  final String minIosVersion;
  final String releaseNotes;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReleaseCandidateEntity &&
          other.version == version &&
          other.buildNumber == buildNumber &&
          other.channel == channel &&
          other.distributionChannel == distributionChannel &&
          other.minAndroidApi == minAndroidApi &&
          other.minIosVersion == minIosVersion &&
          other.releaseNotes == releaseNotes &&
          _stringListsEqual(other.supportedAbis, supportedAbis);

  @override
  int get hashCode => Object.hash(
    version,
    buildNumber,
    channel,
    distributionChannel,
    Object.hashAll(supportedAbis),
    minAndroidApi,
    minIosVersion,
    releaseNotes,
  );
}

/// Honest outcome of evaluating a release candidate against the installed app.
enum UpdateCheckOutcomeKind {
  upToDate,
  updateAvailable,
  dismissedUntilManualCheck,
  downgradeBlocked,
  incompatibleAbiOrOs,
}

class UpdateEvaluationResult {
  const UpdateEvaluationResult({
    required this.outcome,
    required this.message,
    this.candidate,
  });

  final UpdateCheckOutcomeKind outcome;
  final String message;
  final ReleaseCandidateEntity? candidate;

  bool get canInstall => outcome == UpdateCheckOutcomeKind.updateAvailable;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UpdateEvaluationResult &&
          other.outcome == outcome &&
          other.message == message &&
          other.candidate == candidate;

  @override
  int get hashCode => Object.hash(outcome, message, candidate);
}

/// Pure-Dart update policy engine enforcing downgrade protection, ABI/minOS
/// compatibility, channel filtering, and dismiss-once vs manual check rules.
abstract final class UpdatePolicyEvaluator {
  static UpdateEvaluationResult evaluate({
    required DeviceUpdateEnvironment environment,
    required ReleaseCandidateEntity? candidate,
    required bool preReleaseOptIn,
    required String? dismissedVersion,
    required bool isManualCheck,
  }) {
    if (candidate == null) {
      return UpdateEvaluationResult(
        outcome: UpdateCheckOutcomeKind.upToDate,
        message:
            'Checked for updates: you are on the latest version '
            '(${environment.currentVersion}, build ${environment.currentBuildNumber}).',
      );
    }

    final cmp = compareSemver(candidate.version, environment.currentVersion);
    final isDowngrade =
        cmp < 0 ||
        (cmp == 0 && candidate.buildNumber < environment.currentBuildNumber);
    if (isDowngrade) {
      return UpdateEvaluationResult(
        outcome: UpdateCheckOutcomeKind.downgradeBlocked,
        candidate: candidate,
        message:
            'Downgrade blocked: v${candidate.version} (build ${candidate.buildNumber}) '
            'is older than installed v${environment.currentVersion} '
            '(build ${environment.currentBuildNumber}).',
      );
    }

    final isSameVersion =
        cmp == 0 && candidate.buildNumber == environment.currentBuildNumber;
    if (isSameVersion) {
      return UpdateEvaluationResult(
        outcome: UpdateCheckOutcomeKind.upToDate,
        candidate: candidate,
        message:
            'You are already on v${environment.currentVersion} '
            '(build ${environment.currentBuildNumber}).',
      );
    }

    // Channel filter: stable users never get prompted for pre-releases.
    if (candidate.channel == ReleaseChannelKind.preRelease &&
        !preReleaseOptIn) {
      return UpdateEvaluationResult(
        outcome: UpdateCheckOutcomeKind.upToDate,
        message:
            'No stable update available (pre-release v${candidate.version} '
            'skipped because Pre-release updates is off).',
      );
    }

    // ABI check (arm64-v8a / armeabi-v7a on Android, ios-arm64 on iOS).
    if (!candidate.supportedAbis.contains(environment.abi)) {
      return UpdateEvaluationResult(
        outcome: UpdateCheckOutcomeKind.incompatibleAbiOrOs,
        candidate: candidate,
        message:
            'Update v${candidate.version} is incompatible with device ABI '
            '${environment.abi} (package supports: '
            '${candidate.supportedAbis.join(', ')}).',
      );
    }

    // Min OS check (Android API 26+ / iOS 17.0+).
    if (environment.platformOs == UpdatePlatformOs.android) {
      final requiredApi = candidate.minAndroidApi <
              DeviceUpdateEnvironment.minSupportedAndroidApi
          ? DeviceUpdateEnvironment.minSupportedAndroidApi
          : candidate.minAndroidApi;
      if (environment.androidApiLevel < requiredApi) {
        return UpdateEvaluationResult(
          outcome: UpdateCheckOutcomeKind.incompatibleAbiOrOs,
          candidate: candidate,
          message:
              'Update v${candidate.version} requires Android API $requiredApi '
              '(device is API ${environment.androidApiLevel}).',
        );
      }
    } else {
      final minRequired =
          compareSemver(
                candidate.minIosVersion,
                DeviceUpdateEnvironment.minSupportedIosVersion,
              ) <
              0
          ? DeviceUpdateEnvironment.minSupportedIosVersion
          : candidate.minIosVersion;
      if (compareSemver(environment.iosVersion, minRequired) < 0) {
        return UpdateEvaluationResult(
          outcome: UpdateCheckOutcomeKind.incompatibleAbiOrOs,
          candidate: candidate,
          message:
              'Update v${candidate.version} requires iOS $minRequired '
              '(device is iOS ${environment.iosVersion}).',
        );
      }
    }

    // Dismiss once suppresses automatic prompts only; manual check always shows.
    if (!isManualCheck && dismissedVersion == candidate.version) {
      return UpdateEvaluationResult(
        outcome: UpdateCheckOutcomeKind.dismissedUntilManualCheck,
        candidate: candidate,
        message:
            'Update v${candidate.version} was dismissed once. Run a manual '
            'check to review it again.',
      );
    }

    final channelLabel = candidate.distributionChannel.label;
    return UpdateEvaluationResult(
      outcome: UpdateCheckOutcomeKind.updateAvailable,
      candidate: candidate,
      message:
          'Update available (${candidate.channel.label} · $channelLabel): '
          'v${candidate.version} (build ${candidate.buildNumber}).',
    );
  }

  /// Compares two semantic version strings (`major.minor[.patch][-prerelease]`).
  /// Stable release ranks higher than a pre-release of the same core version.
  static int compareSemver(String a, String b) {
    final pa = _ParsedSemver.parse(a);
    final pb = _ParsedSemver.parse(b);
    if (pa.major != pb.major) return pa.major.compareTo(pb.major);
    if (pa.minor != pb.minor) return pa.minor.compareTo(pb.minor);
    if (pa.patch != pb.patch) return pa.patch.compareTo(pb.patch);
    if (pa.preRelease == null && pb.preRelease == null) return 0;
    if (pa.preRelease == null) return 1;
    if (pb.preRelease == null) return -1;
    return pa.preRelease!.compareTo(pb.preRelease!);
  }
}

class _ParsedSemver {
  const _ParsedSemver(this.major, this.minor, this.patch, this.preRelease);

  final int major;
  final int minor;
  final int patch;
  final String? preRelease;

  static _ParsedSemver parse(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final dashIndex = cleaned.indexOf('-');
    final core = dashIndex >= 0 ? cleaned.substring(0, dashIndex) : cleaned;
    final pre = dashIndex >= 0 ? cleaned.substring(dashIndex + 1) : null;
    final parts = core.split('.');
    int partAt(int i) =>
        i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0;
    return _ParsedSemver(partAt(0), partAt(1), partAt(2), pre);
  }
}

bool _stringListsEqual(List<String> a, List<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

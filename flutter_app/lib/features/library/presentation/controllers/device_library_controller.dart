import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../home/data/repositories/authorized_local_home_repository.dart';
import '../../domain/entities/device_library_entities.dart';

@immutable
class DeviceLibraryUiState {
  const DeviceLibraryUiState({
    required this.localFiles,
    this.recognizedHistory = const [],
    this.confirmClearRecognizedOpen = false,
    this.lastExportedRecap,
    this.noticeMessage,
    this.errorMessage,
  });

  final List<LocalAudioFileEntity> localFiles;

  /// Strictly populated from real recognition results — empty by default.
  final List<RecognizedTrackEntity> recognizedHistory;
  final bool confirmClearRecognizedOpen;
  final RecapExportPayloadEntity? lastExportedRecap;
  final String? noticeMessage;
  final String? errorMessage;

  DeviceLibraryUiState copyWith({
    List<LocalAudioFileEntity>? localFiles,
    List<RecognizedTrackEntity>? recognizedHistory,
    bool? confirmClearRecognizedOpen,
    RecapExportPayloadEntity? lastExportedRecap,
    bool clearExportedRecap = false,
    String? noticeMessage,
    bool clearNotice = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return DeviceLibraryUiState(
      localFiles: localFiles ?? this.localFiles,
      recognizedHistory: recognizedHistory ?? this.recognizedHistory,
      confirmClearRecognizedOpen:
          confirmClearRecognizedOpen ?? this.confirmClearRecognizedOpen,
      lastExportedRecap: clearExportedRecap
          ? null
          : (lastExportedRecap ?? this.lastExportedRecap),
      noticeMessage: clearNotice ? null : (noticeMessage ?? this.noticeMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DeviceLibraryUiState &&
          listEquals(other.localFiles, localFiles) &&
          listEquals(other.recognizedHistory, recognizedHistory) &&
          other.confirmClearRecognizedOpen == confirmClearRecognizedOpen &&
          other.lastExportedRecap == lastExportedRecap &&
          other.noticeMessage == noticeMessage &&
          other.errorMessage == errorMessage;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(localFiles),
    Object.hashAll(recognizedHistory),
    confirmClearRecognizedOpen,
    lastExportedRecap,
    noticeMessage,
    errorMessage,
  );
}

/// Manages Local Device Library (authorized local file imports, duplicate
/// prevention, honest missing-file reporting), Recognized History (real results
/// only), and Listening Recap export state.
class DeviceLibraryController extends StateNotifier<DeviceLibraryUiState> {
  DeviceLibraryController({
    List<LocalAudioFileEntity>? initialLocalFiles,
    List<RecognizedTrackEntity> initialRecognized = const [],
    int Function()? nowEpochMs,
  }) : _nowEpochMs =
           nowEpochMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       super(
         DeviceLibraryUiState(
           localFiles: List<LocalAudioFileEntity>.unmodifiable(
             initialLocalFiles ?? buildDefaultLocalFiles(),
           ),
           recognizedHistory: List<RecognizedTrackEntity>.unmodifiable(
             initialRecognized,
           ),
         ),
       );

  final int Function() _nowEpochMs;
  int _seq = 1;

  static List<LocalAudioFileEntity> buildDefaultLocalFiles() {
    final t1 = AuthorizedLocalHomeRepository.catalogById['vyn_local_01']!;
    final t2 = AuthorizedLocalHomeRepository.catalogById['vyn_local_02']!;
    return [
      LocalAudioFileEntity(
        id: 'loc_imp_01',
        filePath: '/Music/VynStudio/midnight_vinyl_study.flac',
        contentFingerprint: 'sha256:vyn_local_01_master',
        track: t1.track,
        sizeBytes: 26400000,
        formatLabel: 'FLAC · 24-bit Local',
        status: LocalAudioFileStatus.ready,
        accentArgb: t1.accentArgb,
        importedAtEpochMs: 1735580000000,
      ),
      LocalAudioFileEntity(
        id: 'loc_imp_02',
        filePath: '/Music/VynStudio/mua_dem_pho_co_ha_noi.wav',
        contentFingerprint: 'sha256:vyn_local_02_master',
        track: t2.track,
        sizeBytes: 31800000,
        formatLabel: 'WAV · Studio Master',
        status: LocalAudioFileStatus.ready,
        accentArgb: t2.accentArgb,
        importedAtEpochMs: 1735585000000,
      ),
    ];
  }

  /// Sample authorized studio candidate for user-triggered import flow.
  static LocalImportCandidateEntity buildSampleAuthorizedCandidate() {
    final t4 = AuthorizedLocalHomeRepository.catalogById['vyn_local_04']!;
    return LocalImportCandidateEntity(
      filePath: '/Music/VynStudio/velvet_rain_on_cedar.flac',
      contentFingerprint: 'sha256:vyn_local_04_master',
      track: t4.track,
      sizeBytes: 28900000,
      formatLabel: 'FLAC · Local Studio',
      accentArgb: t4.accentArgb,
      fileExists: true,
      isAuthorizedFormat: true,
    );
  }

  void dismissNotice() {
    state = state.copyWith(clearNotice: true, clearError: true);
  }

  // ---------------------------------------------------------------------------
  // Local Device Library
  // ---------------------------------------------------------------------------

  /// Imports user-picked local files while strictly preventing duplicate counting
  /// (by content fingerprint OR normalized file path) and rejecting missing or
  /// unsupported files.
  LocalImportBatchResult importAuthorizedFiles(
    List<LocalImportCandidateEntity> candidates,
  ) {
    final existingFingerprints = {
      for (final f in state.localFiles) f.contentFingerprint.trim().toLowerCase(),
    };
    final existingPaths = {
      for (final f in state.localFiles) _normalizePath(f.filePath),
    };

    final added = <LocalAudioFileEntity>[];
    var duplicates = 0;
    var rejected = 0;

    for (final c in candidates) {
      final normPath = _normalizePath(c.filePath);
      final normFp = c.contentFingerprint.trim().toLowerCase();

      if (!c.fileExists || !c.isAuthorizedFormat || normPath.isEmpty || normFp.isEmpty) {
        rejected++;
        continue;
      }
      if (existingFingerprints.contains(normFp) || existingPaths.contains(normPath)) {
        duplicates++;
        continue;
      }

      existingFingerprints.add(normFp);
      existingPaths.add(normPath);

      added.add(
        LocalAudioFileEntity(
          id: 'loc_imp_${_nowEpochMs()}_${_seq++}',
          filePath: c.filePath.trim(),
          contentFingerprint: c.contentFingerprint.trim(),
          track: c.track,
          sizeBytes: c.sizeBytes > 0 ? c.sizeBytes : 0,
          formatLabel: c.formatLabel,
          status: LocalAudioFileStatus.ready,
          accentArgb: c.accentArgb,
          importedAtEpochMs: _nowEpochMs(),
        ),
      );
    }

    final result = LocalImportBatchResult(
      importedFiles: List<LocalAudioFileEntity>.unmodifiable(added),
      duplicateCount: duplicates,
      rejectedCount: rejected,
    );

    if (added.isNotEmpty) {
      state = state.copyWith(
        localFiles: List<LocalAudioFileEntity>.unmodifiable([
          ...added,
          ...state.localFiles,
        ]),
        noticeMessage:
            'Imported ${added.length} local file(s)${duplicates > 0 ? " ($duplicates duplicate skipped)" : ""}${rejected > 0 ? " ($rejected rejected)" : ""}.',
        clearError: true,
      );
    } else if (duplicates > 0 && rejected == 0) {
      state = state.copyWith(
        noticeMessage:
            'Skipped $duplicates duplicate local file(s) — already in Device Library.',
        clearError: true,
      );
    } else if (rejected > 0) {
      state = state.copyWith(
        errorMessage:
            'Rejected $rejected file(s) because they are missing or not an authorized audio format.',
        clearNotice: true,
      );
    }

    return result;
  }

  /// Validates that a local file is physically present before offline playback.
  /// Reports missing files honestly and returns `null` so playback is NOT started.
  LocalAudioFileEntity? resolveForOfflinePlayback(String fileId) {
    final file = _findLocalFile(fileId);
    if (file == null) {
      state = state.copyWith(
        errorMessage: 'Local file record no longer exists.',
        clearNotice: true,
      );
      return null;
    }
    if (file.status == LocalAudioFileStatus.missingFile) {
      state = state.copyWith(
        errorMessage:
            'Missing file: "${file.track.title}" could not be found at ${file.filePath}. Re-import or restore the original file.',
        clearNotice: true,
      );
      return null;
    }
    if (file.status == LocalAudioFileStatus.unsupportedFormat) {
      state = state.copyWith(
        errorMessage:
            'Unsupported audio format for "${file.track.title}".',
        clearNotice: true,
      );
      return null;
    }
    state = state.copyWith(clearError: true);
    return file;
  }

  void markFileMissing(String fileId) {
    final updated = [
      for (final f in state.localFiles)
        if (f.id == fileId)
          f.copyWith(status: LocalAudioFileStatus.missingFile)
        else
          f,
    ];
    state = state.copyWith(
      localFiles: List<LocalAudioFileEntity>.unmodifiable(updated),
      errorMessage: 'Source file reported missing on device storage.',
      clearNotice: true,
    );
  }

  void removeLocalFile(String fileId) {
    final existing = _findLocalFile(fileId);
    if (existing == null) return;
    final remaining = state.localFiles
        .where((f) => f.id != fileId)
        .toList(growable: false);
    state = state.copyWith(
      localFiles: List<LocalAudioFileEntity>.unmodifiable(remaining),
      noticeMessage: 'Removed "${existing.track.title}" from Local Library.',
      clearError: true,
    );
  }

  // ---------------------------------------------------------------------------
  // Recognized History (Real results only — zero fake entries)
  // ---------------------------------------------------------------------------

  bool recordRealRecognitionResult(RecognizedTrackEntity entry) {
    if (entry.track.title.trim().isEmpty || entry.confidencePercent <= 0) {
      return false;
    }
    final deduped = state.recognizedHistory
        .where((e) => e.id != entry.id)
        .toList(growable: false);
    state = state.copyWith(
      recognizedHistory: List<RecognizedTrackEntity>.unmodifiable([
        entry,
        ...deduped,
      ]),
      noticeMessage: 'Saved recognized track "${entry.track.title}".',
      clearError: true,
    );
    return true;
  }

  void removeRecognizedEntry(String entryId) {
    final remaining = state.recognizedHistory
        .where((e) => e.id != entryId)
        .toList(growable: false);
    state = state.copyWith(
      recognizedHistory: List<RecognizedTrackEntity>.unmodifiable(remaining),
      clearError: true,
    );
  }

  void requestClearRecognized() {
    if (state.recognizedHistory.isEmpty) return;
    state = state.copyWith(confirmClearRecognizedOpen: true, clearError: true);
  }

  void cancelClearRecognized() {
    state = state.copyWith(confirmClearRecognizedOpen: false);
  }

  void confirmClearRecognized() {
    if (!state.confirmClearRecognizedOpen) return;
    state = state.copyWith(
      recognizedHistory: const [],
      confirmClearRecognizedOpen: false,
      noticeMessage: 'Cleared recognized history.',
      clearError: true,
    );
  }

  // ---------------------------------------------------------------------------
  // Listening Recap Export
  // ---------------------------------------------------------------------------

  RecapExportPayloadEntity? exportRecap({
    required ListeningRecapEntity recap,
    required int backgroundArgb,
    required int surfaceArgb,
    required int textArgb,
    required int accentArgb,
  }) {
    if (!recap.hasData) {
      state = state.copyWith(
        errorMessage: 'Play tracks first to generate a Listening Recap.',
        clearNotice: true,
      );
      return null;
    }
    final payload = ListeningRecapCalculator.buildExportPayload(
      recap,
      backgroundArgb: backgroundArgb,
      surfaceArgb: surfaceArgb,
      textArgb: textArgb,
      accentArgb: accentArgb,
      generatedAtEpochMs: _nowEpochMs(),
    );
    state = state.copyWith(
      lastExportedRecap: payload,
      noticeMessage: 'Exported Vyn Recap card payload and summary.',
      clearError: true,
    );
    return payload;
  }

  LocalAudioFileEntity? _findLocalFile(String id) {
    for (final f in state.localFiles) {
      if (f.id == id) return f;
    }
    return null;
  }

  static String _normalizePath(String path) =>
      path.trim().replaceAll('\\', '/').toLowerCase();
}

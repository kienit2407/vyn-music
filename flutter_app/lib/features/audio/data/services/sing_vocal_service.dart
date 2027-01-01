import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/sing_entities.dart';

/// Manages real-time DSP Center-Channel Vocal Reduction (`Sing`) and on-demand
/// atomic `.part` -> rename model installation into `<data>/sing/` matching
/// upstream `src/sing/install.rs`. Zero CPU/background work while off.
class SingVocalController extends StateNotifier<SingStateEntity> {
  SingVocalController({
    Directory? modelsDir,
    HttpClient Function()? httpClientFactory,
  }) : _modelsDir = modelsDir,
       _httpClientFactory = httpClientFactory ?? HttpClient.new,
       super(const SingStateEntity());

  final Directory? _modelsDir;
  final HttpClient Function() _httpClientFactory;

  void setMode(SingVocalMode mode) {
    if (!mounted) return;
    state = state.copyWith(
      mode: mode,
      vocalLevelPercent: mode == SingVocalMode.off
          ? 100
          : (state.vocalLevelPercent == 100 ? 15 : state.vocalLevelPercent),
      clearError: true,
    );
  }

  void setVocalLevel(int percent) {
    if (!mounted) return;
    final clamped = percent.clamp(0, 100);
    state = state.copyWith(
      vocalLevelPercent: clamped,
      mode: clamped == 100 ? SingVocalMode.off : state.mode,
      clearError: true,
    );
  }

  /// Applies pure stereo mid-side center-channel vocal reduction to interleaved
  /// float32 PCM `[L0, R0, L1, R1, ...]` when Sing is active.
  static List<double> applyCenterChannelVocalReduction(
    List<double> interleavedStereo, {
    required double attenuation,
  }) {
    final att = attenuation.clamp(0.0, 1.0);
    if (att <= 0.0 || interleavedStereo.length < 2) {
      return List<double>.of(interleavedStereo);
    }
    final out = List<double>.filled(interleavedStereo.length, 0.0);
    for (var i = 0; i + 1 < interleavedStereo.length; i += 2) {
      final l = interleavedStereo[i];
      final r = interleavedStereo[i + 1];
      final mid = 0.5 * (l + r);
      final side = 0.5 * (l - r);
      final reducedMid = mid * (1.0 - att);
      out[i] = (reducedMid + side).clamp(-1.0, 1.0);
      out[i + 1] = (reducedMid - side).clamp(-1.0, 1.0);
    }
    return out;
  }

  /// Checks which UVR ONNX models already exist in `<data>/sing/`.
  Future<void> refreshInstalledModels() async {
    final dir = _modelsDir;
    if (dir == null || !await dir.exists()) return;
    final found = <String>{};
    for (final m in SingModelDescriptor.catalog) {
      final file = File('${dir.path}/${m.fileName}');
      if (await file.exists() && await file.length() > 0) {
        found.add(m.id);
      }
    }
    if (!mounted) return;
    state = state.copyWith(installedModelIds: Set<String>.unmodifiable(found));
  }

  /// Downloads a UVR model atomically via `.part` -> rename into `<data>/sing/`.
  Future<bool> installModel(
    SingModelDescriptor descriptor, {
    Uri? overrideUri,
  }) async {
    final dir = _modelsDir;
    if (dir == null) {
      state = state.copyWith(
        lastError: 'Storage directory unavailable for Sing model install.',
      );
      return false;
    }
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    state = state.copyWith(
      downloadingModelId: descriptor.id,
      downloadProgress: 0.0,
      clearError: true,
    );
    final target = File('${dir.path}/${descriptor.fileName}');
    final part = File('${target.path}.part');
    final client = _httpClientFactory()
      ..connectionTimeout = const Duration(seconds: 15);
    IOSink? sink;
    try {
      final req = await client.getUrl(
        overrideUri ?? Uri.parse(descriptor.downloadUrl),
      );
      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('Model download returned HTTP ${res.statusCode}');
      }
      final total = res.contentLength > 0
          ? res.contentLength
          : descriptor.expectedBytes;
      var received = 0;
      sink = part.openWrite();
      await for (final chunk in res) {
        sink.add(chunk);
        received += chunk.length;
        if (mounted) {
          state = state.copyWith(
            downloadProgress: (received / total).clamp(0.01, 0.99),
          );
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
      if (!mounted) return true;
      final updated = <String>{...state.installedModelIds, descriptor.id};
      state = state.copyWith(
        installedModelIds: Set<String>.unmodifiable(updated),
        clearDownloading: true,
        downloadProgress: 1.0,
      );
      return true;
    } catch (e) {
      await sink?.close();
      if (await part.exists()) await part.delete();
      if (mounted) {
        state = state.copyWith(
          clearDownloading: true,
          lastError: 'Sing model download failed: $e',
        );
      }
      return false;
    } finally {
      client.close(force: true);
    }
  }
}

final singVocalControllerProvider =
    StateNotifierProvider<SingVocalController, SingStateEntity>(
      (ref) => SingVocalController(),
    );

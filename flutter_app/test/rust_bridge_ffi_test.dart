import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyn_flutter/core/bridge/core_gateway.dart';
import 'package:vyn_flutter/core/bridge/frb_core_gateway.dart';

/// Writes an original synthetic 16-bit mono PCM WAV sine wave fixture (zero copyrighted media).
void _writeSyntheticWav(File file, int sampleRate, int durationMs, double freqHz) {
  final totalFrames = (sampleRate * durationMs) ~/ 1000;
  final dataBytes = totalFrames * 2;
  final riffSize = 36 + dataBytes;

  final buffer = ByteData(44 + dataBytes);
  final bytes = buffer.buffer.asUint8List();
  bytes.setRange(0, 4, 'RIFF'.codeUnits);
  buffer.setUint32(4, riffSize, Endian.little);
  bytes.setRange(8, 12, 'WAVE'.codeUnits);
  bytes.setRange(12, 16, 'fmt '.codeUnits);
  buffer.setUint32(16, 16, Endian.little);
  buffer.setUint16(20, 1, Endian.little); // PCM
  buffer.setUint16(22, 1, Endian.little); // mono
  buffer.setUint32(24, sampleRate, Endian.little);
  buffer.setUint32(28, sampleRate * 2, Endian.little); // byte rate
  buffer.setUint16(32, 2, Endian.little); // block align
  buffer.setUint16(34, 16, Endian.little); // bits per sample
  bytes.setRange(36, 40, 'data'.codeUnits);
  buffer.setUint32(40, dataBytes, Endian.little);

  for (var i = 0; i < totalFrames; i++) {
    final t = i / sampleRate;
    final sample = math.sin(2.0 * math.pi * freqHz * t) * 0.5;
    final pcm = (sample * 32767.0).round().clamp(-32768, 32767);
    buffer.setInt16(44 + i * 2, pcm, Endian.little);
  }
  file.writeAsBytesSync(bytes, flush: true);
}

void main() {
  final libPath = Platform.environment['VYN_BRIDGE_LIB_PATH'];

  test(
    'Flutter calls real Rust core over FRB v2, decodes local WAV and shuts down cleanly',
    () async {
      final rootDir = await Directory.systemTemp.createTemp('vyn_flutter_ffi_');
      final dataDir = Directory('${rootDir.path}/data')..createSync();
      final mediaDir = Directory('${rootDir.path}/media')..createSync();
      const trackId = 'aaa12345678';
      _writeSyntheticWav(
        File('${mediaDir.path}/$trackId.wav'),
        16000,
        1000,
        440.0,
      );

      final gateway = FrbCoreGateway(
        externalLibrary: ExternalLibrary.open(libPath!),
      );

      try {
        await gateway.initialize(
          dataDir: dataDir.path,
          localMediaDir: mediaDir.path,
          decodeChunkPaceMs: 1,
        );

        final playingCompleter = Completer<CoreSnapshot>();
        var sawQueueLenOne = false;
        final sub = gateway.watch().listen((snap) {
          if (snap.queueLength == 1) {
            sawQueueLenOne = true;
          }
          if (snap.status == PlaybackStatus.playing &&
              !playingCompleter.isCompleted) {
            playingCompleter.complete(snap);
          }
        });

        await gateway.playTracks(
          const [
            CoreTrack(
              id: trackId,
              title: 'Synthetic 440Hz',
              durationSeconds: 1,
            ),
          ],
          cmdId: 1,
        );

        final playingSnap = await playingCompleter.future.timeout(
          const Duration(seconds: 5),
        );
        expect(playingSnap.status, PlaybackStatus.playing);
        expect(playingSnap.currentTitle, 'Synthetic 440Hz');

        // Poll briefly until real local WAV decoder writes PCM frames.
        var frames = 0;
        final deadline = DateTime.now().add(const Duration(seconds: 3));
        while (DateTime.now().isBefore(deadline)) {
          frames = await gateway.observedPcmFrames();
          if (frames > 0 && sawQueueLenOne) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(frames, greaterThan(0));
        expect(sawQueueLenOne, isTrue);

        await gateway.pause();
        await sub.cancel();
        await gateway.shutdown();

        // Reopen cleanly after shutdown (proves no OnceLock lock-in).
        await gateway.initialize(
          dataDir: dataDir.path,
          localMediaDir: mediaDir.path,
          decodeChunkPaceMs: 1,
        );
        await gateway.shutdown();
      } finally {
        try {
          await gateway.shutdown();
        } catch (_) {}
        if (rootDir.existsSync()) {
          rootDir.deleteSync(recursive: true);
        }
      }
    },
    skip: (libPath == null || libPath.isEmpty)
        ? 'Set VYN_BRIDGE_LIB_PATH to compiled libvyn_bridge_frb.(so|dylib) to run live Rust FFI test'
        : false,
  );
}

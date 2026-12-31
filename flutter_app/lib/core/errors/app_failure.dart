/// Typed, privacy-safe domain failure hierarchy.
/// Never exposes raw filesystem paths, credentials, cookies, or upstream tokens.
sealed class AppFailure implements Exception {
  const AppFailure({
    required this.code,
    required this.recoverable,
    required this.message,
  });

  final String code;
  final bool recoverable;
  final String message;

  @override
  String toString() => 'AppFailure($code, recoverable: $recoverable): $message';
}

final class NotInitializedFailure extends AppFailure {
  const NotInitializedFailure([String message = 'Core session is not initialized'])
      : super(code: 'not_initialized', recoverable: true, message: message);
}

final class SessionClosedFailure extends AppFailure {
  const SessionClosedFailure([String message = 'Playback session is closed'])
      : super(code: 'session_closed', recoverable: true, message: message);
}

final class CommandRejectedFailure extends AppFailure {
  const CommandRejectedFailure({
    required this.reason,
    required super.recoverable,
    super.message = 'Command rejected by core',
  }) : super(code: 'command_rejected');

  final String reason;
}

final class StorageFailure extends AppFailure {
  const StorageFailure({
    required super.recoverable,
    required super.message,
  }) : super(code: 'storage_error');
}

final class PlaybackFailure extends AppFailure {
  const PlaybackFailure({
    required super.recoverable,
    required super.message,
  }) : super(code: 'playback_error');
}

final class AlreadyInitializedFailure extends AppFailure {
  const AlreadyInitializedFailure([
    String message = 'Core session is already initialized',
  ]) : super(code: 'already_initialized', recoverable: true, message: message);
}

final class SoundProfileFailure extends AppFailure {
  const SoundProfileFailure({
    required super.recoverable,
    required super.message,
  }) : super(code: 'sound_profile_error');
}

final class PlaylistIoFailure extends AppFailure {
  const PlaylistIoFailure({
    required super.recoverable,
    required super.message,
  }) : super(code: 'playlist_io_error');
}

final class InvalidInputFailure extends AppFailure {
  const InvalidInputFailure(String message)
      : super(code: 'invalid_argument', recoverable: false, message: message);
}

final class UnknownCoreFailure extends AppFailure {
  const UnknownCoreFailure([
    String message = 'Unexpected core failure',
    String code = 'internal_error',
    bool recoverable = true,
  ]) : super(code: code, recoverable: recoverable, message: message);
}

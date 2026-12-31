// Jam presentation controller (Riverpod StateNotifier).

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/jam_entities.dart';
import '../../domain/repositories/jam_gateway.dart';
import '../../../player/domain/entities/playback_state.dart';

class JamUiState {
  const JamUiState({
    this.phase = JamSessionPhase.idle,
    this.entitlement = JamEntitlementStatus.unconfigured,
    this.activeRoom,
    this.statusMessage,
    this.errorMessage,
  });

  final JamSessionPhase phase;
  final JamEntitlementStatus entitlement;
  final JamRoomEntity? activeRoom;
  final String? statusMessage;
  final String? errorMessage;

  JamUiState copyWith({
    JamSessionPhase? phase,
    JamEntitlementStatus? entitlement,
    JamRoomEntity? activeRoom,
    bool clearActiveRoom = false,
    String? statusMessage,
    bool clearStatusMessage = false,
    String? errorMessage,
    bool clearErrorMessage = false,
  }) {
    return JamUiState(
      phase: phase ?? this.phase,
      entitlement: entitlement ?? this.entitlement,
      activeRoom: clearActiveRoom ? null : (activeRoom ?? this.activeRoom),
      statusMessage:
          clearStatusMessage ? null : (statusMessage ?? this.statusMessage),
      errorMessage:
          clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is JamUiState &&
          phase == other.phase &&
          entitlement == other.entitlement &&
          activeRoom == other.activeRoom &&
          statusMessage == other.statusMessage &&
          errorMessage == other.errorMessage;

  @override
  int get hashCode =>
      Object.hash(phase, entitlement, activeRoom, statusMessage, errorMessage);
}

class JamController extends StateNotifier<JamUiState> {
  JamController({required JamGateway gateway})
      : _gateway = gateway,
        super(const JamUiState());

  final JamGateway _gateway;
  int _opId = 0;

  Future<void> refreshEntitlement() async {
    final opId = ++_opId;
    state = state.copyWith(
      phase: JamSessionPhase.checkingEntitlement,
      clearErrorMessage: true,
    );
    final status = await _gateway.checkEntitlement();
    if (!mounted || opId != _opId) return;
    state = state.copyWith(
      entitlement: status,
      phase: _phaseForEntitlement(status),
      clearErrorMessage: true,
    );
  }

  Future<void> createRoom({String displayName = 'Host'}) async {
    final opId = ++_opId;
    final entitlement = await _gateway.checkEntitlement();
    if (!mounted || opId != _opId) return;
    if (entitlement != JamEntitlementStatus.authorized) {
      state = state.copyWith(
        entitlement: entitlement,
        phase: _phaseForEntitlement(entitlement),
        statusMessage: _messageForEntitlement(entitlement),
        clearErrorMessage: true,
      );
      return;
    }
    state = state.copyWith(
      entitlement: entitlement,
      phase: JamSessionPhase.creating,
      clearErrorMessage: true,
    );
    try {
      final room = await _gateway.createRoom(displayName: displayName);
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        activeRoom: room,
        phase: JamSessionPhase.active,
        statusMessage: 'Room ${room.roomCode} created.',
        clearErrorMessage: true,
      );
    } catch (error) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        phase: JamSessionPhase.error,
        errorMessage: error.toString(),
      );
    }
  }

  Future<void> joinRoom({
    required String roomCode,
    String displayName = 'Guest',
  }) async {
    final trimmed = roomCode.trim();
    if (trimmed.isEmpty) {
      state = state.copyWith(
        phase: JamSessionPhase.error,
        errorMessage: 'Room code is required.',
      );
      return;
    }
    final opId = ++_opId;
    final entitlement = await _gateway.checkEntitlement();
    if (!mounted || opId != _opId) return;
    if (entitlement != JamEntitlementStatus.authorized) {
      state = state.copyWith(
        entitlement: entitlement,
        phase: _phaseForEntitlement(entitlement),
        statusMessage: _messageForEntitlement(entitlement),
        clearErrorMessage: true,
      );
      return;
    }
    state = state.copyWith(
      entitlement: entitlement,
      phase: JamSessionPhase.joining,
      clearErrorMessage: true,
    );
    try {
      final room = await _gateway.joinRoom(roomCode: trimmed, displayName: displayName);
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        activeRoom: room,
        phase: JamSessionPhase.active,
        statusMessage: 'Joined room ${room.roomCode}.',
        clearErrorMessage: true,
      );
    } catch (error) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        phase: JamSessionPhase.error,
        errorMessage: error.toString(),
      );
    }
  }

  Future<void> enqueueTrack(TrackEntity track) async {
    final room = state.activeRoom;
    if (room == null) {
      state = state.copyWith(
        phase: JamSessionPhase.error,
        errorMessage: 'No active jam room.',
      );
      return;
    }
    final opId = ++_opId;
    try {
      final updated = await _gateway.enqueueTrack(roomCode: room.roomCode, track: track);
      if (!mounted || opId != _opId) return;
      state = state.copyWith(activeRoom: updated, clearErrorMessage: true);
    } catch (error) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        phase: JamSessionPhase.error,
        errorMessage: error.toString(),
      );
    }
  }

  Future<void> togglePlayback() async {
    final room = state.activeRoom;
    if (room == null) {
      state = state.copyWith(
        phase: JamSessionPhase.error,
        errorMessage: 'No active jam room.',
      );
      return;
    }
    final opId = ++_opId;
    try {
      final updated = await _gateway.syncPlaybackIntent(
        roomCode: room.roomCode,
        isPlaying: !room.isPlaying,
        activeTrackId: room.activeTrackId,
      );
      if (!mounted || opId != _opId) return;
      state = state.copyWith(activeRoom: updated, clearErrorMessage: true);
    } catch (error) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        phase: JamSessionPhase.error,
        errorMessage: error.toString(),
      );
    }
  }

  Future<void> leaveRoom() async {
    final room = state.activeRoom;
    if (room == null) return;
    final opId = ++_opId;
    state = state.copyWith(phase: JamSessionPhase.leaving, clearErrorMessage: true);
    try {
      await _gateway.leaveRoom(room.roomCode);
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        clearActiveRoom: true,
        phase: JamSessionPhase.idle,
        statusMessage: 'Left room ${room.roomCode}.',
        clearErrorMessage: true,
      );
    } catch (error) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        phase: JamSessionPhase.error,
        errorMessage: error.toString(),
      );
    }
  }

  JamSessionPhase _phaseForEntitlement(JamEntitlementStatus status) {
    switch (status) {
      case JamEntitlementStatus.authorized:
        return JamSessionPhase.idle;
      case JamEntitlementStatus.denied:
        return JamSessionPhase.denied;
      case JamEntitlementStatus.unconfigured:
        return JamSessionPhase.unconfigured;
      case JamEntitlementStatus.unavailable:
        return JamSessionPhase.unavailable;
    }
  }

  String _messageForEntitlement(JamEntitlementStatus status) {
    switch (status) {
      case JamEntitlementStatus.authorized:
        return 'Jam is authorized.';
      case JamEntitlementStatus.denied:
        return 'Jam access was denied for this account.';
      case JamEntitlementStatus.unconfigured:
        return 'Jam service is not configured with an authorized endpoint.';
      case JamEntitlementStatus.unavailable:
        return 'Jam service is currently unavailable.';
    }
  }
}
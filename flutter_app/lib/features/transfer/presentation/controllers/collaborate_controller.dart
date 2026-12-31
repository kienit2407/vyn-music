import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/collaborate_entities.dart';

/// Immutable UI state for the Collaborate Dialog.
class CollaborateUiState {
  const CollaborateUiState({
    this.entitlement,
    this.isLoading = false,
    this.invite,
    this.statusMessage,
    this.errorMessage,
  });

  final CollaborateEntitlementStatus? entitlement;
  final bool isLoading;
  final CollaborateInviteEntity? invite;
  final String? statusMessage;
  final String? errorMessage;

  CollaborateUiState copyWith({
    CollaborateEntitlementStatus? entitlement,
    bool? isLoading,
    CollaborateInviteEntity? invite,
    String? statusMessage,
    String? errorMessage,
    bool clearInvite = false,
    bool clearError = false,
    bool clearStatus = false,
  }) {
    return CollaborateUiState(
      entitlement: entitlement ?? this.entitlement,
      isLoading: isLoading ?? this.isLoading,
      invite: clearInvite ? null : (invite ?? this.invite),
      statusMessage: clearStatus ? null : (statusMessage ?? this.statusMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CollaborateUiState &&
          entitlement == other.entitlement &&
          isLoading == other.isLoading &&
          invite == other.invite &&
          statusMessage == other.statusMessage &&
          errorMessage == other.errorMessage;

  @override
  int get hashCode =>
      Object.hash(entitlement, isLoading, invite, statusMessage, errorMessage);
}

/// Controller for the Collaborate Dialog flow.
class CollaborateController extends StateNotifier<CollaborateUiState> {
  CollaborateController({required CollaborateGateway gateway})
      : _gateway = gateway,
        super(const CollaborateUiState());

  final CollaborateGateway _gateway;
  int _opId = 0;

  Future<void> openForPlaylist({
    required String playlistId,
    required String playlistTitle,
  }) async {
    final opId = ++_opId;
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      clearStatus: true,
    );

    final CollaborateEntitlementStatus entitlement;
    try {
      entitlement = await _gateway.checkEntitlement(playlistId);
    } catch (_) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        isLoading: false,
        entitlement: CollaborateEntitlementStatus.unavailable,
        errorMessage: 'Unable to check collaboration entitlement.',
      );
      return;
    }
    if (!mounted || opId != _opId) return;

    state = state.copyWith(
      isLoading: false,
      entitlement: entitlement,
      statusMessage: switch (entitlement) {
        CollaborateEntitlementStatus.authorized => null,
        CollaborateEntitlementStatus.denied => 'Collaboration was denied.',
        CollaborateEntitlementStatus.unconfigured =>
          'Collaboration is not configured yet.',
        CollaborateEntitlementStatus.unavailable =>
          'Collaboration service is unavailable.',
      },
    );
  }

  Future<void> createInvite({
    required String playlistId,
    required String playlistTitle,
    bool allowEdits = true,
  }) async {
    final opId = ++_opId;
    state = state.copyWith(isLoading: true, clearError: true, clearStatus: true);

    final CollaborateEntitlementStatus entitlement;
    try {
      entitlement = await _gateway.checkEntitlement(playlistId);
    } catch (_) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        isLoading: false,
        entitlement: CollaborateEntitlementStatus.unavailable,
        errorMessage: 'Unable to verify collaboration entitlement.',
      );
      return;
    }
    if (!mounted || opId != _opId) return;

    if (entitlement != CollaborateEntitlementStatus.authorized) {
      state = state.copyWith(
        isLoading: false,
        entitlement: entitlement,
        clearInvite: true,
        errorMessage: switch (entitlement) {
          CollaborateEntitlementStatus.denied =>
            'Collaboration permission denied.',
          CollaborateEntitlementStatus.unconfigured =>
            'Collaboration endpoint is not configured.',
          CollaborateEntitlementStatus.unavailable =>
            'Collaboration service is unavailable.',
          CollaborateEntitlementStatus.authorized => null,
        },
      );
      return;
    }

    final CollaborateInviteEntity invite;
    try {
      invite = await _gateway.createOrLoadInvite(
        playlistId: playlistId,
        playlistTitle: playlistTitle,
        allowEdits: allowEdits,
      );
    } catch (_) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        isLoading: false,
        entitlement: entitlement,
        errorMessage: 'Failed to create the collaboration invite.',
      );
      return;
    }
    if (!mounted || opId != _opId) return;

    state = state.copyWith(
      isLoading: false,
      entitlement: entitlement,
      invite: invite,
      statusMessage: 'Invite ready.',
    );
  }

  Future<void> revokeInvite(String playlistId) async {
    final opId = ++_opId;
    state = state.copyWith(isLoading: true, clearError: true, clearStatus: true);

    try {
      await _gateway.revokeInvite(playlistId);
    } catch (_) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Failed to revoke the collaboration invite.',
      );
      return;
    }
    if (!mounted || opId != _opId) return;

    state = state.copyWith(
      isLoading: false,
      clearInvite: true,
      statusMessage: 'Invite revoked.',
    );
  }
}
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/transfer_entities.dart';
import '../../domain/repositories/transfer_gateway.dart';

/// Immutable UI state for the Playlist Transfer flow.
class TransferUiState {
  const TransferUiState({
    this.phase = TransferPhase.idle,
    this.entitlement,
    this.endpoints = const [],
    this.sourceEndpointId,
    this.destinationEndpointId,
    this.sourcePlaylistId,
    this.destinationPlaylistId,
    this.comparison,
    this.outcomes = const [],
    this.completedCount = 0,
    this.failedCount = 0,
    this.statusMessage,
    this.errorMessage,
  });

  final TransferPhase phase;
  final TransferEntitlementStatus? entitlement;
  final List<TransferEndpointEntity> endpoints;
  final String? sourceEndpointId;
  final String? destinationEndpointId;
  final String? sourcePlaylistId;
  final String? destinationPlaylistId;
  final TransferComparisonEntity? comparison;
  final List<TransferItemOutcome> outcomes;
  final int completedCount;
  final int failedCount;
  final String? statusMessage;
  final String? errorMessage;

  TransferUiState copyWith({
    TransferPhase? phase,
    TransferEntitlementStatus? entitlement,
    List<TransferEndpointEntity>? endpoints,
    String? sourceEndpointId,
    String? destinationEndpointId,
    String? sourcePlaylistId,
    String? destinationPlaylistId,
    TransferComparisonEntity? comparison,
    List<TransferItemOutcome>? outcomes,
    int? completedCount,
    int? failedCount,
    String? statusMessage,
    String? errorMessage,
    bool clearComparison = false,
    bool clearSelection = false,
    bool clearError = false,
    bool clearStatus = false,
  }) {
    return TransferUiState(
      phase: phase ?? this.phase,
      entitlement: entitlement ?? this.entitlement,
      endpoints: endpoints ?? this.endpoints,
      sourceEndpointId:
          clearSelection ? null : (sourceEndpointId ?? this.sourceEndpointId),
      destinationEndpointId: clearSelection
          ? null
          : (destinationEndpointId ?? this.destinationEndpointId),
      sourcePlaylistId:
          clearSelection ? null : (sourcePlaylistId ?? this.sourcePlaylistId),
      destinationPlaylistId: clearSelection
          ? null
          : (destinationPlaylistId ?? this.destinationPlaylistId),
      comparison:
          clearComparison ? null : (comparison ?? this.comparison),
      outcomes: outcomes ?? this.outcomes,
      completedCount: completedCount ?? this.completedCount,
      failedCount: failedCount ?? this.failedCount,
      statusMessage: clearStatus ? null : (statusMessage ?? this.statusMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TransferUiState &&
          phase == other.phase &&
          entitlement == other.entitlement &&
          endpoints.length == other.endpoints.length &&
          sourceEndpointId == other.sourceEndpointId &&
          destinationEndpointId == other.destinationEndpointId &&
          sourcePlaylistId == other.sourcePlaylistId &&
          destinationPlaylistId == other.destinationPlaylistId &&
          comparison == other.comparison &&
          outcomes.length == other.outcomes.length &&
          completedCount == other.completedCount &&
          failedCount == other.failedCount &&
          statusMessage == other.statusMessage &&
          errorMessage == other.errorMessage;

  @override
  int get hashCode => Object.hash(
        phase,
        entitlement,
        endpoints.length,
        sourceEndpointId,
        destinationEndpointId,
        sourcePlaylistId,
        destinationPlaylistId,
        comparison,
        outcomes.length,
        completedCount,
        failedCount,
        statusMessage,
        errorMessage,
      );
}

/// Controller orchestrating entitlement check, endpoint selection,
/// comparison and transfer for the Playlist Transfer flow.
class TransferController extends StateNotifier<TransferUiState> {
  TransferController({required TransferGateway gateway})
      : _gateway = gateway,
        super(const TransferUiState());

  final TransferGateway _gateway;
  int _opId = 0;

  Future<void> loadEndpoints() async {
    final opId = ++_opId;
    state = state.copyWith(
      phase: TransferPhase.checkingEntitlement,
      clearError: true,
      clearStatus: true,
    );

    final TransferEntitlementStatus entitlement;
    try {
      entitlement = await _gateway.checkEntitlement();
    } catch (_) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        phase: TransferPhase.unavailable,
        entitlement: TransferEntitlementStatus.unavailable,
        errorMessage: 'Unable to check transfer entitlement.',
      );
      return;
    }
    if (!mounted || opId != _opId) return;

    switch (entitlement) {
      case TransferEntitlementStatus.denied:
        state = state.copyWith(
          phase: TransferPhase.denied,
          entitlement: entitlement,
          statusMessage: 'Transfer access was denied.',
        );
        return;
      case TransferEntitlementStatus.unconfigured:
        state = state.copyWith(
          phase: TransferPhase.unconfigured,
          entitlement: entitlement,
          statusMessage: 'No transfer endpoints are configured yet.',
        );
        return;
      case TransferEntitlementStatus.unavailable:
        state = state.copyWith(
          phase: TransferPhase.unavailable,
          entitlement: entitlement,
          statusMessage: 'Transfer service is unavailable.',
        );
        return;
      case TransferEntitlementStatus.authorized:
        break;
    }

    state = state.copyWith(
      phase: TransferPhase.checkingEntitlement,
      entitlement: entitlement,
    );

    final List<TransferEndpointEntity> endpoints;
    try {
      endpoints = await _gateway.listEndpoints();
    } catch (_) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        phase: TransferPhase.error,
        errorMessage: 'Failed to load transfer endpoints.',
      );
      return;
    }
    if (!mounted || opId != _opId) return;

    final authorized =
        endpoints.where((endpoint) => endpoint.isAuthorized).toList();

    String? sourceEndpointId;
    String? sourcePlaylistId;
    String? destinationEndpointId;
    String? destinationPlaylistId;
    if (authorized.length >= 2) {
      final source = authorized.first;
      final destination = authorized[1];
      if (source.playlists.isNotEmpty) {
        sourceEndpointId = source.id;
        sourcePlaylistId = source.playlists.first.id;
      }
      if (destination.playlists.isNotEmpty) {
        destinationEndpointId = destination.id;
        destinationPlaylistId = destination.playlists.first.id;
      }
    }

    state = state.copyWith(
      phase: TransferPhase.idle,
      endpoints: authorized,
      sourceEndpointId: sourceEndpointId,
      sourcePlaylistId: sourcePlaylistId,
      destinationEndpointId: destinationEndpointId,
      destinationPlaylistId: destinationPlaylistId,
      clearComparison: true,
      outcomes: const [],
      completedCount: 0,
      failedCount: 0,
      statusMessage: authorized.isEmpty
          ? 'No authorized transfer endpoints found.'
          : null,
    );
  }

  void selectSource(String endpointId, String playlistId) {
    if (!mounted) return;
    state = state.copyWith(
      sourceEndpointId: endpointId,
      sourcePlaylistId: playlistId,
      clearComparison: true,
      clearError: true,
    );
  }

  void selectDestination(String endpointId, String playlistId) {
    if (!mounted) return;
    state = state.copyWith(
      destinationEndpointId: endpointId,
      destinationPlaylistId: playlistId,
      clearComparison: true,
      clearError: true,
    );
  }

  Future<void> compareSelected() async {
    final opId = ++_opId;
    final sourceEndpointId = state.sourceEndpointId;
    final sourcePlaylistId = state.sourcePlaylistId;
    final destinationEndpointId = state.destinationEndpointId;
    final destinationPlaylistId = state.destinationPlaylistId;

    if (sourceEndpointId == null ||
        sourcePlaylistId == null ||
        destinationEndpointId == null ||
        destinationPlaylistId == null) {
      state = state.copyWith(
        errorMessage: 'Select both a source and a destination playlist.',
      );
      return;
    }
    if (sourceEndpointId == destinationEndpointId &&
        sourcePlaylistId == destinationPlaylistId) {
      state = state.copyWith(
        errorMessage: 'Source and destination playlists must be different.',
      );
      return;
    }

    state = state.copyWith(
      phase: TransferPhase.checkingEntitlement,
      clearError: true,
      clearStatus: true,
    );

    final TransferEntitlementStatus entitlement;
    try {
      entitlement = await _gateway.checkEntitlement();
    } catch (_) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        phase: TransferPhase.unavailable,
        entitlement: TransferEntitlementStatus.unavailable,
        errorMessage: 'Unable to check transfer entitlement.',
      );
      return;
    }
    if (!mounted || opId != _opId) return;

    if (entitlement != TransferEntitlementStatus.authorized) {
      state = state.copyWith(
        phase: entitlement == TransferEntitlementStatus.denied
            ? TransferPhase.denied
            : entitlement == TransferEntitlementStatus.unconfigured
                ? TransferPhase.unconfigured
                : TransferPhase.unavailable,
        entitlement: entitlement,
        errorMessage: 'Transfer entitlement is not authorized.',
      );
      return;
    }

    state = state.copyWith(
      phase: TransferPhase.comparing,
      entitlement: entitlement,
    );

    final TransferComparisonEntity comparison;
    try {
      comparison = await _gateway.comparePlaylists(
        sourceEndpointId: sourceEndpointId,
        destinationEndpointId: destinationEndpointId,
        sourcePlaylistId: sourcePlaylistId,
        destinationPlaylistId: destinationPlaylistId,
      );
    } catch (_) {
      if (!mounted || opId != _opId) return;
      state = state.copyWith(
        phase: TransferPhase.error,
        errorMessage: 'Failed to compare playlists.',
      );
      return;
    }
    if (!mounted || opId != _opId) return;

    state = state.copyWith(
      phase: TransferPhase.readyToTransfer,
      comparison: comparison,
      outcomes: const [],
      completedCount: 0,
      failedCount: 0,
      statusMessage: '${comparison.toCopyCount} track(s) ready to copy.',
    );
  }

  Future<void> startTransfer() async {
    final opId = ++_opId;
    final comparison = state.comparison;
    if (comparison == null) {
      state = state.copyWith(errorMessage: 'Run comparison before transfer.');
      return;
    }
    if (state.entitlement != TransferEntitlementStatus.authorized) {
      state = state.copyWith(
        errorMessage: 'Transfer requires an authorized entitlement.',
      );
      return;
    }

    final toCopy = comparison.items
        .where((item) => item.kind == TransferTrackDiffKind.toCopy)
        .toList();

    state = state.copyWith(
      phase: TransferPhase.transferring,
      outcomes: const [],
      completedCount: 0,
      failedCount: 0,
      clearError: true,
      statusMessage: null,
    );

    final outcomes = <TransferItemOutcome>[];
    var completed = 0;
    var failed = 0;

    for (final item in toCopy) {
      if (!mounted || opId != _opId) return;
      outcomes.add(
        TransferItemOutcome(
          track: item.track,
          status: TransferItemOutcomeStatus.transferring,
        ),
      );
      state = state.copyWith(outcomes: List<TransferItemOutcome>.from(outcomes));

      TransferItemOutcome outcome;
      try {
        outcome = await _gateway.transferTrack(
          destinationEndpointId: comparison.destinationEndpointId,
          destinationPlaylistId: comparison.destinationPlaylistId,
          track: item.track,
        );
      } catch (error) {
        outcome = TransferItemOutcome(
          track: item.track,
          status: TransferItemOutcomeStatus.failed,
          errorMessage: error.toString(),
        );
      }
      if (!mounted || opId != _opId) return;

      outcomes[outcomes.length - 1] = outcome;
      if (outcome.status == TransferItemOutcomeStatus.succeeded) {
        completed++;
      } else if (outcome.status == TransferItemOutcomeStatus.failed) {
        failed++;
      }
      state = state.copyWith(
        outcomes: List<TransferItemOutcome>.from(outcomes),
        completedCount: completed,
        failedCount: failed,
      );
    }

    if (!mounted || opId != _opId) return;
    state = state.copyWith(
      phase: TransferPhase.completed,
      statusMessage:
          'Transferred $completed track(s); $failed failed.',
    );
  }
}
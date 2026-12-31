import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/authorized_local_discovery_repository.dart';
import '../../domain/repositories/discovery_repository.dart';

/// Shared Discovery repository provider for Explore, Search, and Collection
/// Detail screens (`MIGRATION_PLAN.md` §3.2, §12 Phase 8).
final discoveryRepositoryProvider = Provider<DiscoveryRepository>(
  (ref) => const AuthorizedLocalDiscoveryRepository(),
);

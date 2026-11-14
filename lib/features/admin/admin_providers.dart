import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/app_user.dart';
import '../../models/cafe_info.dart';
import '../../providers/auth_provider.dart';
import 'admin_service.dart';

final adminServiceProvider = Provider<AdminService>((ref) => AdminService());

/// Whether the signed-in account is a platform admin.
final isAdminProvider = StreamProvider.autoDispose<bool>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return Stream.value(false);
  return ref.watch(adminServiceProvider).isAdmin(user.uid);
});

final adminCafesProvider = StreamProvider.autoDispose<List<CafeInfo>>(
  (ref) => ref.watch(adminServiceProvider).cafes(),
);

final adminOwnersProvider = StreamProvider.autoDispose<Map<String, AppUser>>(
  (ref) => ref.watch(adminServiceProvider).ownersByCafe(),
);

final adminCafeProvider = Provider.autoDispose.family<CafeInfo?, String>(
  (ref, id) => ref
      .watch(adminCafesProvider)
      .valueOrNull
      ?.where((c) => c.id == id)
      .firstOrNull,
);

final adminUsageProvider = FutureProvider.autoDispose.family<CafeUsage, String>(
  (ref, id) => ref.watch(adminServiceProvider).usage(id),
);

final adminNoteProvider = StreamProvider.autoDispose.family<String, String>(
  (ref, id) => ref.watch(adminServiceProvider).note(id),
);

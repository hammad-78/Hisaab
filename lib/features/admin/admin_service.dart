import 'package:cloud_firestore/cloud_firestore.dart';

import '../../models/app_user.dart';
import '../../models/cafe_info.dart';

/// Counts shown on a cafe's admin page.
class CafeUsage {
  final int shops;
  final int waiters;
  final int menuItems;
  final int saleLines;
  final DateTime? lastSaleAt;

  const CafeUsage({
    required this.shops,
    required this.waiters,
    required this.menuItems,
    required this.saleLines,
    required this.lastSaleAt,
  });
}

/// Everything the platform admin does. The security rules only let accounts
/// listed in /admins use these calls.
class AdminService {
  AdminService({FirebaseFirestore? db})
    : _db = db ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  Stream<bool> isAdmin(String uid) =>
      _db.collection('admins').doc(uid).snapshots().map((s) => s.exists);

  Stream<List<CafeInfo>> cafes() => _db
      .collection('cafes')
      .snapshots()
      .map(
        (q) => q.docs.map(CafeInfo.fromDoc).toList()
          ..sort(
            (a, b) => (b.createdAt ?? DateTime.now()).compareTo(
              a.createdAt ?? DateTime.now(),
            ),
          ),
      );

  /// Owner profiles keyed by their cafe id.
  Stream<Map<String, AppUser>> ownersByCafe() => _db
      .collection('users')
      .where('role', isEqualTo: 'owner')
      .snapshots()
      .map(
        (q) => {
          for (final d in q.docs)
            if ((d.data()['cafeId'] as String?) != null)
              d.data()['cafeId'] as String: AppUser.fromMap(d.id, d.data()),
        },
      );

  DocumentReference<Map<String, dynamic>> _cafe(String id) =>
      _db.collection('cafes').doc(id);

  /// Switches the cafe on. [until] null means no end date.
  Future<void> activate(String cafeId, {DateTime? until}) =>
      _cafe(cafeId).update({
        'status': 'active',
        'activeUntil': until == null
            ? FieldValue.delete()
            : Timestamp.fromDate(until),
      });

  Future<void> suspend(String cafeId) =>
      _cafe(cafeId).update({'status': 'suspended'});

  /// Puts the cafe back on trial with [totalDays] days counted from signup.
  Future<void> setTrial(String cafeId, {required int totalDays}) =>
      _cafe(cafeId).update({
        'status': 'trial',
        'trialDays': totalDays,
        'activeUntil': FieldValue.delete(),
      });

  Future<void> setLimits(String cafeId, CafeLimits limits) =>
      _cafe(cafeId).update({'limits': limits.toMap()});

  Future<void> setFeatures(String cafeId, CafeFeatures features) =>
      _cafe(cafeId).update({'features': features.toMap()});

  Stream<String> note(String cafeId) => _db
      .collection('adminNotes')
      .doc(cafeId)
      .snapshots()
      .map((d) => (d.data()?['text'] ?? '') as String);

  Future<void> setNote(String cafeId, String note) =>
      _db.collection('adminNotes').doc(cafeId).set({'text': note.trim()});

  Future<CafeUsage> usage(String cafeId) async {
    final c = _cafe(cafeId);
    final results = await Future.wait([
      c.collection('shops').count().get(),
      c.collection('waiters').count().get(),
      c.collection('items').count().get(),
      c.collection('sales').count().get(),
      c
          .collection('sales')
          .orderBy('createdAt', descending: true)
          .limit(1)
          .get(),
    ]);
    final last = (results[4] as QuerySnapshot<Map<String, dynamic>>).docs;
    return CafeUsage(
      shops: (results[0] as AggregateQuerySnapshot).count ?? 0,
      waiters: (results[1] as AggregateQuerySnapshot).count ?? 0,
      menuItems: (results[2] as AggregateQuerySnapshot).count ?? 0,
      saleLines: (results[3] as AggregateQuerySnapshot).count ?? 0,
      lastSaleAt: last.isEmpty
          ? null
          : (last.first.data()['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}

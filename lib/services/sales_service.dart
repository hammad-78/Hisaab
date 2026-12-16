import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/format.dart';
import '../models/item.dart';
import '../models/sale.dart';
import '../models/waiter.dart';

typedef OrderLine = ({Item item, int qty});

class SalesService {
  SalesService({FirebaseFirestore? db})
    : _db = db ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _sales(String cafeId) =>
      _db.collection('cafes').doc(cafeId).collection('sales');

  /// Saves one order as one sale document per line, all written in a single
  /// batch with a shared orderId. Name and price are copied into each line so
  /// later menu changes never alter past reports.
  Future<void> addOrder({
    required String cafeId,
    required String shopId,
    required String managerUid,
    required Waiter waiter,
    required List<OrderLine> lines,
  }) {
    final col = _sales(cafeId);
    final orderId = col.doc().id;
    final day = dayKey(DateTime.now());
    final batch = _db.batch();
    for (final l in lines) {
      batch.set(col.doc(), {
        'orderId': orderId,
        'shopId': shopId,
        'waiterId': waiter.id,
        'waiterName': waiter.name,
        'itemId': l.item.id,
        'itemName': l.item.name,
        'qty': l.qty,
        'unitPrice': l.item.price,
        'total': l.item.price * l.qty,
        'day': day,
        'createdAt': FieldValue.serverTimestamp(),
        'createdBy': managerUid,
      });
    }
    return batch.commit();
  }

  /// Today's sale lines for one shop, newest first. Both filters are equality
  /// checks, so no composite index is needed; sorting happens here.
  Stream<List<Sale>> salesForDay(String cafeId, String shopId, String day) =>
      _sales(cafeId)
          .where('shopId', isEqualTo: shopId)
          .where('day', isEqualTo: day)
          .snapshots()
          .map((q) {
            final list = q.docs.map(Sale.fromDoc).toList();
            // A line still waiting for its server timestamp is the newest.
            list.sort(
              (a, b) => (b.createdAt ?? DateTime.now()).compareTo(
                a.createdAt ?? DateTime.now(),
              ),
            );
            return list;
          });

  /// All sale lines in the cafe between two day keys (inclusive).
  /// A range on a single field needs no composite index; shop filtering is
  /// done in the app so the owner never has to create one either.
  Stream<List<Sale>> salesInRange(
    String cafeId,
    String fromDay,
    String toDay,
  ) => _sales(cafeId)
      .where('day', isGreaterThanOrEqualTo: fromDay)
      .where('day', isLessThanOrEqualTo: toDay)
      .snapshots()
      .map((q) => q.docs.map(Sale.fromDoc).toList());

  /// One shop's sale lines between two day keys (inclusive). Managers may
  /// only read their own shop's sales, so their reports use this query.
  Stream<List<Sale>> shopSalesInRange(
    String cafeId,
    String shopId,
    String fromDay,
    String toDay,
  ) => _sales(cafeId)
      .where('shopId', isEqualTo: shopId)
      .where('day', isGreaterThanOrEqualTo: fromDay)
      .where('day', isLessThanOrEqualTo: toDay)
      .snapshots()
      .map((q) => q.docs.map(Sale.fromDoc).toList());

  /// Cancels (or revives) a whole order. The order is kept, so the owner can
  /// still see it, but cancelled orders never count in sales or reports.
  Future<void> setOrderCancelled(
    String cafeId,
    SaleOrder order, {
    required bool cancelled,
  }) {
    final batch = _db.batch();
    for (final l in order.lines) {
      batch.update(_sales(cafeId).doc(l.id), {
        'cancelled': cancelled,
        'cancelledAt': cancelled ? FieldValue.serverTimestamp() : null,
      });
    }
    return batch.commit();
  }
}

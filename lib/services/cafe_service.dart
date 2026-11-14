import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../models/cafe_info.dart';
import '../models/item.dart';
import '../models/shop.dart';
import '../models/waiter.dart';

class CafeService {
  CafeService({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  /// Creates the owner's cafe and links it to their profile.
  /// Two sequential writes: the profile rule checks the cafe already exists.
  Future<void> createCafe({
    required String ownerUid,
    required String name,
  }) async {
    final ref = _db.collection('cafes').doc();
    await ref.set({
      'name': name.trim(),
      'ownerId': ownerUid,
      'createdAt': FieldValue.serverTimestamp(),
      // Every new cafe starts on a free trial; the admin activates it after
      // payment. The security rules insist on exactly these values.
      'status': 'trial',
      'trialDays': 3,
    });
    await _db.collection('users').doc(ownerUid).update({'cafeId': ref.id});
  }

  /// Live access status, limits and feature flags of the cafe.
  Stream<CafeInfo> cafeInfo(String cafeId) => _db
      .collection('cafes')
      .doc(cafeId)
      .snapshots()
      .where((d) => d.exists)
      .map(CafeInfo.fromDoc);

  Stream<String> cafeName(String cafeId) => _db
      .collection('cafes')
      .doc(cafeId)
      .snapshots()
      .map((s) => (s.data()?['name'] ?? '') as String);

  CollectionReference<Map<String, dynamic>> _col(String cafeId, String name) =>
      _db.collection('cafes').doc(cafeId).collection(name);

  static int _byName(dynamic a, dynamic b) => (a.name as String)
      .toLowerCase()
      .compareTo((b.name as String).toLowerCase());

  // ---- menu items: each shop has its own, managed by its manager ----

  /// Every item in the cafe (owner only: counts per shop).
  Stream<List<Item>> items(String cafeId) => _col(
    cafeId,
    'items',
  ).orderBy('name').snapshots().map((q) => q.docs.map(Item.fromDoc).toList());

  /// One shop's menu. Sorted here: filter + orderBy would need an index.
  Stream<List<Item>> shopItems(String cafeId, String shopId) =>
      _col(cafeId, 'items')
          .where('shopId', isEqualTo: shopId)
          .snapshots()
          .map((q) => q.docs.map(Item.fromDoc).toList()..sort(_byName));

  /// Creates an item for [shopId], or renames/re-prices an existing one.
  /// An item never moves to another shop.
  Future<void> saveItem(
    String cafeId, {
    required String shopId,
    String? id,
    required String name,
    required num price,
  }) {
    final data = {'name': name.trim(), 'price': price};
    final col = _col(cafeId, 'items');
    return id == null
        ? col.add({
            ...data,
            'shopId': shopId,
            'createdAt': FieldValue.serverTimestamp(),
          })
        : col.doc(id).update(data);
  }

  Future<void> deleteItem(String cafeId, String id) =>
      _col(cafeId, 'items').doc(id).delete();

  // ---- waiters: each belongs to one shop, managed by its manager ----

  /// Every waiter in the cafe (owner only).
  Stream<List<Waiter>> waiters(String cafeId) => _col(
    cafeId,
    'waiters',
  ).orderBy('name').snapshots().map((q) => q.docs.map(Waiter.fromDoc).toList());

  /// One shop's waiters, sorted by name.
  Stream<List<Waiter>> shopWaiters(String cafeId, String shopId) =>
      _col(cafeId, 'waiters')
          .where('shopId', isEqualTo: shopId)
          .snapshots()
          .map((q) => q.docs.map(Waiter.fromDoc).toList()..sort(_byName));

  Future<void> saveWaiter(
    String cafeId, {
    required String shopId,
    String? id,
    required String name,
  }) {
    final col = _col(cafeId, 'waiters');
    return id == null
        ? col.add({
            'name': name.trim(),
            'shopId': shopId,
            'createdAt': FieldValue.serverTimestamp(),
          })
        : col.doc(id).update({'name': name.trim()});
  }

  Future<void> deleteWaiter(String cafeId, String id) =>
      _col(cafeId, 'waiters').doc(id).delete();

  Stream<List<Shop>> shops(String cafeId) => _db
      .collection('cafes')
      .doc(cafeId)
      .collection('shops')
      .orderBy('createdAt')
      .snapshots()
      .map((q) => q.docs.map(Shop.fromDoc).toList());

  Stream<bool> shopActive(String cafeId, String shopId) => _col(cafeId, 'shops')
      .doc(shopId)
      .snapshots()
      .where((d) => d.exists)
      .map((d) => (d.data()?['active'] ?? true) as bool);

  /// Deactivated shops keep all their data; the manager just can't log in.
  Future<void> setShopActive(String cafeId, Shop shop, bool active) =>
      _col(cafeId, 'shops').doc(shop.id).update({'active': active});

  /// Renames a shop and its manager, and optionally changes the manager's
  /// login email.
  ///
  /// An Auth email can't be changed for another user from the app, so a new
  /// login is created for [newEmail] (with [newPassword]) and the shop moves
  /// to it. The old login's profile is marked disabled, which signs that
  /// manager out and blocks them. Shop data is untouched.
  Future<void> updateShop({
    required String cafeId,
    required Shop shop,
    required String shopName,
    required String managerName,
    String? newEmail,
    String? newPassword,
  }) async {
    final email = newEmail?.trim() ?? '';
    final changeEmail =
        email.isNotEmpty &&
        email.toLowerCase() != shop.managerEmail.toLowerCase();

    if (!changeEmail) {
      final batch = _db.batch();
      batch.update(_col(cafeId, 'shops').doc(shop.id), {
        'name': shopName.trim(),
        'managerName': managerName.trim(),
      });
      if (shop.managerUid.isNotEmpty) {
        batch.update(_db.collection('users').doc(shop.managerUid), {
          'name': managerName.trim(),
        });
      }
      await batch.commit();
      return;
    }

    final secondary = await Firebase.initializeApp(
      name: 'manager-email-${DateTime.now().microsecondsSinceEpoch}',
      options: Firebase.app().options,
    );
    final secondaryAuth = FirebaseAuth.instanceFor(app: secondary);
    try {
      final cred = await secondaryAuth.createUserWithEmailAndPassword(
        email: email,
        password: newPassword ?? '',
      );
      final newUid = cred.user!.uid;
      try {
        final batch = _db.batch();
        batch.set(_db.collection('users').doc(newUid), {
          'name': managerName.trim(),
          'email': email,
          'role': 'manager',
          'cafeId': cafeId,
          'shopId': shop.id,
        });
        if (shop.managerUid.isNotEmpty) {
          batch.update(_db.collection('users').doc(shop.managerUid), {
            'disabled': true,
          });
        }
        batch.update(_col(cafeId, 'shops').doc(shop.id), {
          'name': shopName.trim(),
          'managerName': managerName.trim(),
          'managerUid': newUid,
          'managerEmail': email,
        });
        await batch.commit();
      } catch (e) {
        await cred.user!.delete();
        rethrow;
      }
    } finally {
      await secondaryAuth.signOut();
      await secondary.delete();
    }
  }

  /// Creates a shop and its manager login.
  ///
  /// The Auth account is created on a temporary second Firebase app so the
  /// owner stays signed in. The Firestore docs are written with the owner's
  /// own session, which is what the security rules expect.
  Future<void> createShopWithManager({
    required String cafeId,
    required String shopName,
    required String managerName,
    required String managerEmail,
    required String managerPassword,
  }) async {
    final secondary = await Firebase.initializeApp(
      name: 'manager-creator-${DateTime.now().microsecondsSinceEpoch}',
      options: Firebase.app().options,
    );
    final secondaryAuth = FirebaseAuth.instanceFor(app: secondary);

    try {
      final cred = await secondaryAuth.createUserWithEmailAndPassword(
        email: managerEmail.trim(),
        password: managerPassword,
      );
      final managerUid = cred.user!.uid;

      try {
        final shopRef = _db
            .collection('cafes')
            .doc(cafeId)
            .collection('shops')
            .doc();
        final batch = _db.batch();
        batch.set(shopRef, {
          'name': shopName.trim(),
          'managerUid': managerUid,
          'managerName': managerName.trim(),
          'managerEmail': managerEmail.trim(),
          'createdAt': FieldValue.serverTimestamp(),
        });
        batch.set(_db.collection('users').doc(managerUid), {
          'name': managerName.trim(),
          'email': managerEmail.trim(),
          'role': 'manager',
          'cafeId': cafeId,
          'shopId': shopRef.id,
        });
        await batch.commit();
      } catch (e) {
        // Don't leave an orphan login behind if the database write failed.
        await cred.user!.delete();
        rethrow;
      }
    } finally {
      await secondaryAuth.signOut();
      await secondary.delete();
    }
  }
}

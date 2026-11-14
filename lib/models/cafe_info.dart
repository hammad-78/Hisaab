import 'package:cloud_firestore/cloud_firestore.dart';

/// Per-cafe caps set by the platform admin.
class CafeLimits {
  final int shops;
  final int managers;
  final int waitersPerShop;

  const CafeLimits({
    this.shops = defaultShops,
    this.managers = defaultManagers,
    this.waitersPerShop = defaultWaitersPerShop,
  });

  static const defaultShops = 3;
  static const defaultManagers = 3;
  static const defaultWaitersPerShop = 15;

  factory CafeLimits.fromMap(Map<String, dynamic>? m) => CafeLimits(
    shops: (m?['shops'] as num?)?.toInt() ?? defaultShops,
    managers: (m?['managers'] as num?)?.toInt() ?? defaultManagers,
    waitersPerShop:
        (m?['waitersPerShop'] as num?)?.toInt() ?? defaultWaitersPerShop,
  );

  Map<String, dynamic> toMap() => {
    'shops': shops,
    'managers': managers,
    'waitersPerShop': waitersPerShop,
  };
}

/// Features the admin can switch on or off per cafe. Everything is on unless
/// the admin turned it off.
class CafeFeatures {
  final bool reportsExport; // View PDF / View Excel in reports
  final bool cancelOrders; // managers cancelling / reviving orders

  const CafeFeatures({this.reportsExport = true, this.cancelOrders = true});

  factory CafeFeatures.fromMap(Map<String, dynamic>? m) => CafeFeatures(
    reportsExport: (m?['reportsExport'] ?? true) as bool,
    cancelOrders: (m?['cancelOrders'] ?? true) as bool,
  );

  Map<String, dynamic> toMap() => {
    'reportsExport': reportsExport,
    'cancelOrders': cancelOrders,
  };
}

enum CafeStatus { trial, active, suspended }

/// Why a cafe can or cannot use the app right now.
enum AccessState {
  trial, // inside the free trial
  active, // paid / switched on by the admin
  trialEnded, // trial over, waiting for the admin to activate
  subscriptionEnded, // an "active until" date has passed
  suspended, // switched off by the admin
}

class CafeInfo {
  final String id;
  final String name;
  final String ownerId;
  final CafeStatus status;
  final DateTime? createdAt;
  final int trialDays;
  final DateTime? activeUntil;
  final CafeLimits limits;
  final CafeFeatures features;

  const CafeInfo({
    required this.id,
    required this.name,
    required this.ownerId,
    required this.status,
    required this.createdAt,
    required this.trialDays,
    required this.activeUntil,
    required this.limits,
    required this.features,
  });

  factory CafeInfo.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    return CafeInfo(
      id: d.id,
      name: (m['name'] ?? '') as String,
      ownerId: (m['ownerId'] ?? '') as String,
      // Cafes made before access control existed have no status: active.
      status: switch (m['status']) {
        'trial' => CafeStatus.trial,
        'suspended' => CafeStatus.suspended,
        _ => CafeStatus.active,
      },
      createdAt: (m['createdAt'] as Timestamp?)?.toDate(),
      trialDays: ((m['trialDays'] ?? 3) as num).toInt(),
      activeUntil: (m['activeUntil'] as Timestamp?)?.toDate(),
      limits: CafeLimits.fromMap(m['limits'] as Map<String, dynamic>?),
      features: CafeFeatures.fromMap(m['features'] as Map<String, dynamic>?),
    );
  }

  /// When the free trial ends (null if the cafe has no creation time yet,
  /// i.e. the server timestamp is still pending).
  DateTime? get trialEndsAt => createdAt?.add(Duration(days: trialDays));

  AccessState accessAt(DateTime now) {
    switch (status) {
      case CafeStatus.suspended:
        return AccessState.suspended;
      case CafeStatus.active:
        final until = activeUntil;
        return until != null && !now.isBefore(until)
            ? AccessState.subscriptionEnded
            : AccessState.active;
      case CafeStatus.trial:
        final end = trialEndsAt;
        // A pending server timestamp means "just created": still in trial.
        return end != null && !now.isBefore(end)
            ? AccessState.trialEnded
            : AccessState.trial;
    }
  }

  AccessState get access => accessAt(DateTime.now());

  bool get canUse =>
      access == AccessState.trial || access == AccessState.active;

  /// Whole days left in the trial / subscription, or null if not applicable.
  int? get daysLeft {
    final now = DateTime.now();
    final end = switch (access) {
      AccessState.trial => trialEndsAt,
      AccessState.active => activeUntil,
      _ => null,
    };
    if (end == null) return null;
    final hours = end.difference(now).inHours;
    return (hours / 24).ceil().clamp(0, 100000);
  }
}

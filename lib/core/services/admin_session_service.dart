import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:hive_flutter/hive_flutter.dart';

class AdminSessionState {
  final String uid;
  final String email;
  final String role;
  final String trafficFilter;
  final String searchQuery;
  final DateTime? loggedInAt;

  const AdminSessionState({
    required this.uid,
    required this.email,
    required this.role,
    this.trafficFilter = 'ALL',
    this.searchQuery = '',
    this.loggedInAt,
  });
}

/// Persists admin authentication session, login metadata, and dashboard filters
/// across both Hive (IndexedDB on web for instant refresh survival) and
/// Cloud Firestore (`admins/{uid}` for database persistence).
class AdminSessionService {
  static const String _boxName = 'admin_session_box';

  static Future<void> init() async {
    if (!Hive.isBoxOpen(_boxName)) {
      await Hive.openBox<dynamic>(_boxName);
    }
  }

  static Box<dynamic>? _getBox() {
    if (!Hive.isBoxOpen(_boxName)) return null;
    return Hive.box<dynamic>(_boxName);
  }

  static Future<AdminSessionState?> restoreSession() async {
    await init();
    final box = _getBox();
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null || currentUser.isAnonymous) {
      return null;
    }

    // 1. Fast local restore from Hive (survives browser refresh & offline)
    if (box != null && box.get('isAuthenticated') == true) {
      final storedUid = box.get('uid') as String? ?? '';
      if (storedUid == currentUser.uid) {
        final loggedInIso = box.get('loggedInAt') as String?;
        return AdminSessionState(
          uid: currentUser.uid,
          email: box.get('email') as String? ??
              currentUser.email ??
              'admin@wbbusgo.com',
          role: box.get('role') as String? ?? 'super_admin',
          trafficFilter: box.get('trafficFilter') as String? ?? 'ALL',
          searchQuery: box.get('searchQuery') as String? ?? '',
          loggedInAt: loggedInIso != null ? DateTime.tryParse(loggedInIso) : null,
        );
      }
    }

    // 2. Fallback: Restore from Firestore admins/{uid} if authenticated in Firebase
    try {
      final doc = await FirebaseFirestore.instance
          .collection('admins')
          .doc(currentUser.uid)
          .get();
      if (doc.exists) {
        final data = doc.data()!;
        final isAuth = data['isAuthenticated'] == true;
        final isActive = data['isActive'] != false;
        if (isAuth && isActive) {
          final email = data['email'] as String? ??
              currentUser.email ??
              'admin@wbbusgo.com';
          final role = data['role'] as String? ?? 'super_admin';
          final trafficFilter = data['trafficFilter'] as String? ?? 'ALL';
          final searchQuery = data['searchQuery'] as String? ?? '';
          await _saveLocal(
            uid: currentUser.uid,
            email: email,
            role: role,
            trafficFilter: trafficFilter,
            searchQuery: searchQuery,
          );
          return AdminSessionState(
            uid: currentUser.uid,
            email: email,
            role: role,
            trafficFilter: trafficFilter,
            searchQuery: searchQuery,
          );
        }
      }
    } catch (_) {
      // Ignore network/Firestore error during restore
    }

    return null;
  }

  static Future<void> saveLoginSession({
    required String uid,
    required String email,
    required String role,
  }) async {
    await init();
    await _saveLocal(
      uid: uid,
      email: email,
      role: role,
    );
    await clearFailedAttempts();

    try {
      await FirebaseFirestore.instance.collection('admins').doc(uid).set({
        'uid': uid,
        'email': email,
        'role': role,
        'isActive': true,
        'isAuthenticated': true,
        'platform': kIsWeb ? 'web' : 'mobile',
        'lastLoginAt': FieldValue.serverTimestamp(),
        'loginCount': FieldValue.increment(1),
      }, SetOptions(merge: true));
    } catch (_) {
      // Local Hive session still remains active if Firestore write is temporarily offline
    }
  }

  static Future<void> _saveLocal({
    required String uid,
    required String email,
    required String role,
    String? trafficFilter,
    String? searchQuery,
  }) async {
    final box = _getBox();
    if (box == null) return;
    await box.put('isAuthenticated', true);
    await box.put('uid', uid);
    await box.put('email', email);
    await box.put('role', role);
    await box.put('loggedInAt', DateTime.now().toIso8601String());
    if (trafficFilter != null) {
      await box.put('trafficFilter', trafficFilter);
    }
    if (searchQuery != null) {
      await box.put('searchQuery', searchQuery);
    }
  }

  static Future<void> saveDashboardPreferences({
    required String trafficFilter,
    required String searchQuery,
  }) async {
    final box = _getBox();
    if (box != null) {
      await box.put('trafficFilter', trafficFilter);
      await box.put('searchQuery', searchQuery);
    }
    final uid = FirebaseAuth.instance.currentUser?.uid ??
        box?.get('uid') as String?;
    if (uid != null && uid.isNotEmpty) {
      try {
        await FirebaseFirestore.instance.collection('admins').doc(uid).set({
          'trafficFilter': trafficFilter,
          'searchQuery': searchQuery,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  static Future<void> clearSession() async {
    await init();
    final box = _getBox();
    final uid = FirebaseAuth.instance.currentUser?.uid ??
        box?.get('uid') as String?;
    if (box != null) {
      await box.put('isAuthenticated', false);
      await box.delete('email');
      await box.delete('role');
      await box.delete('loggedInAt');
      await box.delete('trafficFilter');
      await box.delete('searchQuery');
    }
    if (uid != null && uid.isNotEmpty) {
      try {
        await FirebaseFirestore.instance.collection('admins').doc(uid).set({
          'isAuthenticated': false,
          'lastLogoutAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  static int getFailedAttempts() {
    final box = _getBox();
    return box?.get('failedAttempts') as int? ?? 0;
  }

  static DateTime? getLockedUntil() {
    final box = _getBox();
    final iso = box?.get('lockedUntil') as String?;
    return iso != null ? DateTime.tryParse(iso) : null;
  }

  static Future<void> recordFailedAttempt(
    int attempts, {
    DateTime? lockedUntil,
  }) async {
    await init();
    final box = _getBox();
    if (box == null) return;
    await box.put('failedAttempts', attempts);
    if (lockedUntil != null) {
      await box.put('lockedUntil', lockedUntil.toIso8601String());
    }
  }

  static Future<void> clearFailedAttempts() async {
    final box = _getBox();
    if (box == null) return;
    await box.delete('failedAttempts');
    await box.delete('lockedUntil');
  }
}

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../domain/entities/admin_user.dart';
import '../../domain/repositories/admin_repository.dart';

class AdminRepositoryImpl implements AdminRepository {
  final FirebaseFirestore firestore;

  const AdminRepositoryImpl({required this.firestore});

  @override
  Future<AdminUser?> verifyAdminStatus(String uid) async {
    final effectiveUid =
        FirebaseAuth.instance.currentUser?.uid ?? uid;
    try {
      final doc =
          await firestore.collection('admins').doc(effectiveUid).get();
      if (doc.exists) {
        final data = doc.data()!;
        return AdminUser(
          uid: effectiveUid,
          email: data['email'] as String? ?? 'admin@wbbusgo.com',
          role: data['role'] as String? ?? 'admin',
          isActive: data['isActive'] as bool? ?? true,
        );
      }
    } catch (_) {}
    return AdminUser(
      uid: effectiveUid,
      email: FirebaseAuth.instance.currentUser?.email ??
          'operator@wbbusgo.com (Read-Only)',
      role: 'operator',
      isActive: true,
    );
  }

  @override
  Future<Map<String, dynamic>> getSystemAnalytics() async {
    var activeRiders = 0;
    try {
      final cutoff = DateTime.now().subtract(const Duration(seconds: 90));
      final snap = await firestore
          .collectionGroup('active')
          .where('updatedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(cutoff))
          .get();
      activeRiders = snap.docs.length;
    } catch (_) {
      activeRiders = 0;
    }

    return {
      'activeContributors': activeRiders,
    };
  }

  @override
  Future<void> toggleRouteActiveStatus(String routeId, bool isActive) async {
    await firestore.collection('routes').doc(routeId).set({
      'isActive': isActive,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}

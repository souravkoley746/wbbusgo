import '../entities/admin_user.dart';

abstract class AdminRepository {
  Future<AdminUser?> verifyAdminStatus(String uid);
  Future<Map<String, dynamic>> getSystemAnalytics();
  Future<void> toggleRouteActiveStatus(String routeId, bool isActive);
}

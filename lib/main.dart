import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:provider/provider.dart';

import 'firebase_options.dart';
import 'core/constants/app_colors.dart';
import 'core/services/admin_session_service.dart';
import 'core/services/stop_arrival_history_service.dart';
import 'data/datasources/bus_local_datasource.dart';
import 'data/datasources/ride_tracking_remote_datasource.dart';
import 'data/repositories/admin_repository_impl.dart';
import 'data/repositories/bus_repository_impl.dart';
import 'data/repositories/feedback_repository_impl.dart';
import 'data/repositories/ride_tracking_repository_impl.dart';
import 'domain/repositories/admin_repository.dart';
import 'domain/repositories/bus_repository.dart';
import 'domain/repositories/feedback_repository.dart';
import 'domain/repositories/ride_tracking_repository.dart';
import 'presentation/providers/bus_search_provider.dart';
import 'presentation/providers/ride_session_provider.dart';
import 'presentation/screens/home_screen.dart';
import 'presentation/screens/privacy_policy_screen.dart';
import 'presentation/screens/web/admin_dashboard_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
  );

  if (FirebaseAuth.instance.currentUser == null) {
    await FirebaseAuth.instance.signInAnonymously();
  }
  final sessionId = FirebaseAuth.instance.currentUser!.uid;

  await Hive.initFlutter();
  await BusLocalDataSource.init();
  await StopArrivalHistoryService.init();
  await AdminSessionService.init();

  final busRepository = BusRepositoryImpl(BusLocalDataSource());
  final rideTrackingRepository = RideTrackingRepositoryImpl(
    RideTrackingRemoteDataSource(firestore: FirebaseFirestore.instance),
  );
  final feedbackRepository = FeedbackRepositoryImpl(firestore: FirebaseFirestore.instance);
  final adminRepository = AdminRepositoryImpl(firestore: FirebaseFirestore.instance);

  runApp(WestBengalSmartBusApp(
    busRepository: busRepository,
    rideTrackingRepository: rideTrackingRepository,
    feedbackRepository: feedbackRepository,
    adminRepository: adminRepository,
    sessionId: sessionId,
  ));
}

class WestBengalSmartBusApp extends StatelessWidget {
  final BusRepository busRepository;
  final RideTrackingRepository rideTrackingRepository;
  final FeedbackRepository feedbackRepository;
  final AdminRepository adminRepository;
  final String sessionId;

  const WestBengalSmartBusApp({
    super.key,
    required this.busRepository,
    required this.rideTrackingRepository,
    required this.feedbackRepository,
    required this.adminRepository,
    required this.sessionId,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<BusRepository>.value(value: busRepository),
        Provider<RideTrackingRepository>.value(value: rideTrackingRepository),
        Provider<FeedbackRepository>.value(value: feedbackRepository),
        Provider<AdminRepository>.value(value: adminRepository),
        ChangeNotifierProvider(create: (_) => BusSearchProvider(busRepository)),
        ChangeNotifierProvider(
          create: (_) => RideSessionProvider(
            rideTrackingRepository,
            sessionId: sessionId,
          ),
        ),
      ],
      child: MaterialApp(
        title: 'WBBus Go',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorSchemeSeed: AppColors.primary,
          brightness: Brightness.light,
        ),
        darkTheme: ThemeData(
          useMaterial3: true,
          colorSchemeSeed: AppColors.primary,
          brightness: Brightness.dark,
        ),
        themeMode: ThemeMode.system,
        initialRoute: '/',
        routes: {
          '/': (_) => const HomeScreen(),
          '/admin': (_) => const AdminDashboardScreen(),
          '/privacy': (_) => const PrivacyPolicyScreen(),
        },
      ),
    );
  }
}

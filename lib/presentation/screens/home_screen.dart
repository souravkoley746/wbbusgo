import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/bus_search_provider.dart';
import '../providers/ride_session_provider.dart';
import 'web/web_landing_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<BusSearchProvider>().loadInitialData();
    });
  }

  @override
  Widget build(BuildContext context) {
    final rideProvider = context.watch<RideSessionProvider>();
    final sessionId = rideProvider.sessionId;

    return WebLandingScreen(sessionId: sessionId);
  }
}

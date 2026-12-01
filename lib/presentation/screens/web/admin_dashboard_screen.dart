import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/admin_session_service.dart';
import '../../../core/services/google_traffic_service.dart';
import '../../../domain/entities/admin_user.dart';
import '../../../domain/entities/bus.dart';
import '../../../domain/entities/feedback_item.dart';
import '../../../domain/entities/route_geometry.dart';
import '../../../domain/repositories/admin_repository.dart';
import '../../../domain/repositories/bus_repository.dart';
import '../../../domain/repositories/feedback_repository.dart';
import '../live_map_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final _idController = TextEditingController();
  final _passwordController = TextEditingController();
  final _searchController = TextEditingController();
  bool _isRestoringSession = true;
  bool _isAuthenticated = false;
  bool _obscurePassword = true;
  bool _isAuthenticating = false;
  String? _authError;
  int _failedAttempts = 0;
  DateTime? _lockedUntil;

  bool _isLoading = false;
  AdminUser? _admin;
  int _activeContributors = 0;
  List<Bus> _buses = [];
  Map<String, int> _liveRidersByBus = {};
  Map<String, RouteTrafficSummary> _trafficByRoute = {};
  List<FeedbackItem> _feedbackList = [];
  String _searchQuery = '';
  String _trafficFilter = 'ALL'; // ALL, MODERATE_HEAVY, CLEAR
  int _busListLimit = 25;

  @override
  void initState() {
    super.initState();
    _restorePersistedSession();
  }

  Future<void> _restorePersistedSession() async {
    await AdminSessionService.init();
    _failedAttempts = AdminSessionService.getFailedAttempts();
    _lockedUntil = AdminSessionService.getLockedUntil();

    final restored = await AdminSessionService.restoreSession();
    final user = FirebaseAuth.instance.currentUser;

    if (!mounted) return;
    if (restored != null) {
      _searchController.text = restored.searchQuery;
      setState(() {
        _isAuthenticated = true;
        _isRestoringSession = false;
        _trafficFilter = restored.trafficFilter;
        _searchQuery = restored.searchQuery;
        _admin = AdminUser(
          uid: restored.uid,
          email: restored.email,
          role: restored.role,
          isActive: true,
        );
      });
      await _loadAdminData();
      return;
    }

    if (user != null && !user.isAnonymous && user.email != null) {
      setState(() {
        _isAuthenticated = true;
        _isRestoringSession = false;
      });
      await _loadAdminData();
      return;
    }

    setState(() => _isRestoringSession = false);
  }

  @override
  void dispose() {
    _idController.dispose();
    _passwordController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    final now = DateTime.now();
    if (_lockedUntil != null && now.isBefore(_lockedUntil!)) {
      final secs = _lockedUntil!.difference(now).inSeconds + 1;
      setState(() => _authError = 'Too many failed attempts. Try again in ${secs}s.');
      return;
    }

    final enteredId = _idController.text.trim();
    final enteredPass = _passwordController.text;
    if (enteredId.isEmpty || enteredPass.isEmpty) {
      setState(() => _authError = 'Please enter both Admin ID and Password.');
      return;
    }

    setState(() {
      _isAuthenticating = true;
      _authError = null;
    });

    // Verify strictly against Firebase Email/Password Auth + Firestore admins/{uid}
    try {
      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: enteredId,
        password: enteredPass,
      );
      final uid = cred.user?.uid;
      if (uid != null) {
        final adminDoc =
            await FirebaseFirestore.instance.collection('admins').doc(uid).get();
        if (adminDoc.exists && (adminDoc.data()?['isActive'] != false)) {
          final role = adminDoc.data()?['role'] as String? ?? 'super_admin';
          await AdminSessionService.saveLoginSession(
            uid: uid,
            email: enteredId,
            role: role,
          );
          if (!mounted) return;
          setState(() {
            _isAuthenticated = true;
            _isAuthenticating = false;
            _failedAttempts = 0;
            _lockedUntil = null;
            _admin = AdminUser(
              uid: uid,
              email: enteredId,
              role: role,
              isActive: true,
            );
          });
          await _loadAdminData();
          return;
        }
      }
      await FirebaseAuth.instance.signOut();
      await FirebaseAuth.instance.signInAnonymously();
    } catch (_) {
      // Invalid Firebase credentials -> handled below
    }

    if (!mounted) return;
    _failedAttempts++;
    final lockedUntil = _failedAttempts >= 5
        ? DateTime.now().add(const Duration(seconds: 30))
        : null;
    await AdminSessionService.recordFailedAttempt(
      _failedAttempts,
      lockedUntil: lockedUntil,
    );
    if (!mounted) return;
    setState(() {
      _isAuthenticating = false;
      if (_failedAttempts >= 5) {
        _lockedUntil = lockedUntil;
        _authError = 'Too many failed attempts. Locked for 30 seconds.';
      } else {
        _authError =
            'Invalid Admin ID or Password (${5 - _failedAttempts} attempts left).';
      }
    });
  }

  Future<void> _handleLogout() async {
    _idController.clear();
    _passwordController.clear();
    _searchController.clear();
    await AdminSessionService.clearSession();
    final user = FirebaseAuth.instance.currentUser;
    if (user != null && !user.isAnonymous) {
      await FirebaseAuth.instance.signOut();
      await FirebaseAuth.instance.signInAnonymously();
    }
    if (!mounted) return;
    setState(() {
      _isAuthenticated = false;
      _buses = [];
      _trafficByRoute = {};
      _feedbackList = [];
      _searchQuery = '';
      _trafficFilter = 'ALL';
      _authError = null;
    });
  }

  Future<void> _loadAdminData() async {
    setState(() => _isLoading = true);
    try {
      final adminRepo = context.read<AdminRepository>();
      final busRepo = context.read<BusRepository>();
      final feedbackRepo = context.read<FeedbackRepository>();

      final results = await Future.wait([
        adminRepo.verifyAdminStatus('current_admin'),
        adminRepo.getSystemAnalytics(),
        busRepo.getAllBuses(),
        feedbackRepo.getAllFeedback().catchError((_) => <FeedbackItem>[]),
      ]);

      final admin = results[0] as AdminUser?;
      final analytics = results[1] as Map<String, dynamic>;
      final buses = results[2] as List<Bus>;
      final feedback = results[3] as List<FeedbackItem>;

      if (mounted) {
        setState(() {
          _admin = admin;
          _activeContributors = analytics['activeContributors'] as int? ?? 0;
          _buses = buses;
          _feedbackList = feedback;
          _isLoading = false;
        });
      }

      // Load live rider counts & initial visible route traffic in background without blocking UI
      _loadBackgroundLiveStats(buses, analytics);
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadBackgroundLiveStats(
      List<Bus> buses, Map<String, dynamic> analytics) async {
    final riderCounts = <String, int>{};
    final cutoff = DateTime.now().subtract(const Duration(seconds: 90));
    try {
      final snap = await FirebaseFirestore.instance
          .collectionGroup('active')
          .where('updatedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(cutoff))
          .get();
      for (final doc in snap.docs) {
        final busId = doc.reference.parent.parent?.id;
        if (busId != null) {
          riderCounts[busId] = (riderCounts[busId] ?? 0) + 1;
        }
      }
    } catch (_) {}

    final totalRiders = riderCounts.values.fold<int>(0, (a, b) => a + b);
    if (mounted) {
      setState(() {
        _liveRidersByBus = riderCounts;
        if (totalRiders > 0) {
          _activeContributors = totalRiders;
        }
      });
    }

    // Fetch live TomTom traffic for the top 12 visible buses progressively
    await _fetchTrafficForSlice(buses.take(12).toList());
  }

  Future<void> _fetchTrafficForSlice(List<Bus> slice) async {
    for (final b in slice) {
      if (!mounted) return;
      if (_trafficByRoute.containsKey(b.routeId)) continue;
      final summary = await GoogleTrafficService.fetchRouteTraffic(b);
      if (mounted) {
        setState(() {
          _trafficByRoute[b.routeId] = summary;
        });
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isRestoringSession) {
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).canPop()
                ? Navigator.of(context).pop()
                : Navigator.of(context).pushReplacementNamed('/'),
          ),
          title: const Text('WBBus Go — Admin Access'),
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (!_isAuthenticated) {
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).canPop()
                ? Navigator.of(context).pop()
                : Navigator.of(context).pushReplacementNamed('/'),
          ),
          title: const Text('WBBus Go — Admin Access'),
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                elevation: 4,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.lock_outline,
                          size: 48, color: AppColors.primary),
                      const SizedBox(height: 12),
                      const Text(
                        'Admin Control Center Login',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Authorized administrators only. Enter your Admin ID and Password to manage fleet & routes.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 12.5, color: Colors.grey.shade600),
                      ),
                      const SizedBox(height: 20),
                      TextField(
                        controller: _idController,
                        keyboardType: TextInputType.emailAddress,
                        decoration: InputDecoration(
                          labelText: 'Admin ID / Email',
                          prefixIcon: const Icon(Icons.person_outline),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onSubmitted: (_) => _handleLogin(),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _passwordController,
                        obscureText: _obscurePassword,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.key_outlined),
                          suffixIcon: IconButton(
                            icon: Icon(_obscurePassword
                                ? Icons.visibility_off
                                : Icons.visibility),
                            onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword),
                          ),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onSubmitted: (_) => _handleLogin(),
                      ),
                      if (_authError != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.staleRed.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.staleRed),
                          ),
                          child: Text(
                            _authError!,
                            style: const TextStyle(
                                color: AppColors.staleRed,
                                fontSize: 12,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _isAuthenticating ? null : _handleLogin,
                        icon: _isAuthenticating
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.login),
                        label: Text(
                          _isAuthenticating
                              ? 'Verifying...'
                              : 'Unlock Admin Panel',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final totalStops =
        _buses.fold<int>(0, (acc, b) => acc + b.routeStops.length);
    final trafficEntries = _trafficByRoute.values.where((t) => t.isAvailable).toList();
    final avgDelay = trafficEntries.isEmpty
        ? 0.0
        : trafficEntries
                .map((t) => t.trafficDelayMinutes ?? 0)
                .reduce((a, b) => a + b) /
            trafficEntries.length;
    final totalAlerts = trafficEntries.fold<int>(
        0, (acc, t) => acc + t.incidents.length);
    final congestedCount = trafficEntries
        .where((t) =>
            t.overallLevel == CongestionLevel.moderate ||
            t.overallLevel == CongestionLevel.heavyCongestion)
        .length;

    final filteredBuses = _buses.where((b) {
      final q = _searchQuery.trim().toLowerCase();
      final matchesQuery = q.isEmpty ||
          b.name.toLowerCase().contains(q) ||
          b.source.toLowerCase().contains(q) ||
          b.destination.toLowerCase().contains(q) ||
          (b.registrationNumber?.toLowerCase().contains(q) ?? false);
      if (!matchesQuery) return false;

      final t = _trafficByRoute[b.routeId];
      if (_trafficFilter == 'MODERATE_HEAVY') {
        return t?.overallLevel == CongestionLevel.moderate ||
            t?.overallLevel == CongestionLevel.heavyCongestion;
      }
      if (_trafficFilter == 'CLEAR') {
        return t?.overallLevel == CongestionLevel.freeFlowing;
      }
      return true;
    }).toList();

    final allIncidents = <MapEntry<String, TrafficIncident>>[];
    for (final b in _buses) {
      final t = _trafficByRoute[b.routeId];
      if (t != null) {
        for (final inc in t.incidents) {
          allIncidents.add(MapEntry('${b.source} → ${b.destination}', inc));
        }
      }
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).canPop()
              ? Navigator.of(context).pop()
              : Navigator.of(context).pushReplacementNamed('/'),
        ),
        title: const Text('WBBus Go — Operations Control Center'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Refresh Live Telemetry',
            icon: const Icon(Icons.refresh),
            onPressed: _loadAdminData,
          ),
          IconButton(
            tooltip: 'Lock / Logout Admin',
            icon: const Icon(Icons.logout),
            onPressed: _handleLogout,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // OPERATOR / ADMIN STATUS HEADER
                  Card(
                    color: AppColors.primary.withValues(alpha: 0.08),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          const Icon(Icons.verified_user,
                              color: AppColors.primary, size: 32),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Session: ${_admin?.email ?? "operator@wbbusgo.com"}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold, fontSize: 15),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  'Role: ${(_admin?.role ?? "operator").toUpperCase()} • Live TomTom + Firestore Telemetry Active',
                                  style: const TextStyle(
                                      color: AppColors.googleMapsGreenDark,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // RESPONSIVE KPI GRID
                  const Text('Live System Operations & Fleet KPIs',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth > 900
                          ? 4
                          : (constraints.maxWidth > 520 ? 2 : 1);
                      final cardWidth =
                          (constraints.maxWidth - (cols - 1) * 12) / cols;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          SizedBox(
                            width: cardWidth,
                            child: StatCard(
                              title: 'Live Active Riders',
                              value: '$_activeContributors',
                              subtitle: 'Sharing GPS right now',
                              icon: Icons.wifi_tethering,
                              color: Colors.blue,
                            ),
                          ),
                          SizedBox(
                            width: cardWidth,
                            child: StatCard(
                              title: 'Fleet & Stops',
                              value: '${_buses.length} / $totalStops',
                              subtitle: 'Verified WB corridors',
                              icon: Icons.alt_route,
                              color: Colors.purple,
                            ),
                          ),
                          SizedBox(
                            width: cardWidth,
                            child: StatCard(
                              title: 'Congested Corridors',
                              value: '$congestedCount / ${trafficEntries.length}',
                              subtitle: '$totalAlerts live TomTom alerts',
                              icon: Icons.traffic,
                              color: congestedCount > 0
                                  ? Colors.orange
                                  : AppColors.googleMapsGreen,
                            ),
                          ),
                          SizedBox(
                            width: cardWidth,
                            child: StatCard(
                              title: 'Avg Live Traffic Delay',
                              value: '${avgDelay.toStringAsFixed(1)} min',
                              subtitle: 'Across monitored routes',
                              icon: Icons.timer,
                              color: avgDelay >= 15
                                  ? AppColors.staleRed
                                  : AppColors.googleMapsGreen,
                            ),
                          ),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 28),

                  // FLEET & LIVE CORRIDOR MONITOR
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      const Text('Fleet & Live Route Monitor',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                      Wrap(
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            label: Text('All (${_buses.length})'),
                            selected: _trafficFilter == 'ALL',
                            onSelected: (_) {
                              setState(() => _trafficFilter = 'ALL');
                              AdminSessionService.saveDashboardPreferences(
                                trafficFilter: 'ALL',
                                searchQuery: _searchQuery,
                              );
                            },
                          ),
                          ChoiceChip(
                            label: Text('Busy ($congestedCount)'),
                            selected: _trafficFilter == 'MODERATE_HEAVY',
                            onSelected: (_) {
                              setState(() => _trafficFilter = 'MODERATE_HEAVY');
                              AdminSessionService.saveDashboardPreferences(
                                trafficFilter: 'MODERATE_HEAVY',
                                searchQuery: _searchQuery,
                              );
                            },
                          ),
                          ChoiceChip(
                            label: const Text('Clear'),
                            selected: _trafficFilter == 'CLEAR',
                            onSelected: (_) {
                              setState(() => _trafficFilter = 'CLEAR');
                              AdminSessionService.saveDashboardPreferences(
                                trafficFilter: 'CLEAR',
                                searchQuery: _searchQuery,
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Filter by bus name, registration, source, or destination...',
                      prefixIcon: const Icon(Icons.search),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      isDense: true,
                    ),
                    onChanged: (v) {
                      setState(() {
                        _searchQuery = v;
                        _busListLimit = 25;
                      });
                      AdminSessionService.saveDashboardPreferences(
                        trafficFilter: _trafficFilter,
                        searchQuery: v,
                      );
                    },
                  ),
                  const SizedBox(height: 12),

                  ...filteredBuses.take(_busListLimit).map((bus) {
                    final riders = _liveRidersByBus[bus.id] ?? 0;
                    final traffic = _trafficByRoute[bus.routeId];
                    final tColor = switch (traffic?.overallLevel) {
                      CongestionLevel.heavyCongestion => AppColors.staleRed,
                      CongestionLevel.moderate => Colors.orange.shade800,
                      CongestionLevel.freeFlowing => AppColors.googleMapsGreenDark,
                      _ => Colors.grey,
                    };
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: riders > 0
                              ? AppColors.googleMapsGreenLight
                              : Colors.grey.shade200,
                          child: Icon(
                            Icons.directions_bus,
                            color: riders > 0
                                ? AppColors.googleMapsGreenDark
                                : Colors.black54,
                          ),
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${bus.name}${bus.registrationNumber != null ? " (${bus.registrationNumber})" : ""}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 14),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: riders > 0
                                    ? AppColors.googleMapsGreenLight
                                    : Colors.grey.shade100,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '$riders Live',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: riders > 0
                                      ? AppColors.googleMapsGreenDark
                                      : Colors.grey.shade700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 2),
                            Text(
                              '${bus.source} → ${bus.destination} • ${bus.routeStops.length} stops',
                              style: const TextStyle(fontSize: 12),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              traffic?.statusText ?? 'Tap Inspect for live traffic',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: tColor),
                            ),
                          ],
                        ),
                        trailing: OutlinedButton(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => LiveMapScreen(bus: bus)),
                          ),
                          child: const Text('Inspect'),
                        ),
                      ),
                    );
                  }),

                  if (filteredBuses.length > _busListLimit) ...[
                    const SizedBox(height: 8),
                    Center(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.expand_more_rounded),
                        label: Text(
                            'Load 25 More (${filteredBuses.length - _busListLimit} remaining)'),
                        onPressed: () {
                          final nextSlice = filteredBuses
                              .skip(_busListLimit)
                              .take(12)
                              .toList();
                          setState(() => _busListLimit += 25);
                          _fetchTrafficForSlice(nextSlice);
                        },
                      ),
                    ),
                  ],

                  const SizedBox(height: 24),

                  // LIVE TRAFFIC INCIDENTS FEED
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Live Highway & City Traffic Alerts',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                      Text('${allIncidents.length} active'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (allIncidents.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(18),
                        child: Center(
                            child: Text('No active TomTom incidents reported.')),
                      ),
                    )
                  else
                    ...allIncidents.take(10).map((entry) {
                      final routeLabel = entry.key;
                      final inc = entry.value;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          dense: true,
                          leading: Icon(
                            inc.iconCategory == 9
                                ? Icons.construction
                                : Icons.warning_amber_rounded,
                            color: inc.magnitudeOfDelay >= 3
                                ? AppColors.staleRed
                                : Colors.orange.shade700,
                          ),
                          title: Text(inc.description,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(
                            '$routeLabel${inc.fromRoad != null ? " • ${inc.fromRoad}" : ""}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      );
                    }),

                  const SizedBox(height: 24),

                  // PASSENGER FEEDBACK REVIEW
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Passenger Feedback & Reports',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                      Text('${_feedbackList.length} submissions'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_feedbackList.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(
                          child: Text(
                              'No feedback submissions visible (requires admin claim or new submissions).'),
                        ),
                      ),
                    )
                  else
                    ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _feedbackList.length,
                      itemBuilder: (context, index) {
                        final item = _feedbackList[index];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: Icon(
                              item.category == FeedbackCategory.bugReport
                                  ? Icons.bug_report
                                  : (item.category ==
                                          FeedbackCategory.featureRequest
                                      ? Icons.lightbulb
                                      : Icons.feedback),
                              color: item.category == FeedbackCategory.bugReport
                                  ? Colors.red
                                  : AppColors.primary,
                            ),
                            title: Text(item.title,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            subtitle: Text(
                                '${item.description}\nContact: ${item.contactEmail ?? "N/A"}'),
                            trailing: Text(
                              '${item.createdAt.day}/${item.createdAt.month}/${item.createdAt.year}',
                              style: const TextStyle(
                                  color: Colors.grey, fontSize: 12),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
    );
  }
}

class StatCard extends StatelessWidget {
  final String title;
  final String value;
  final String? subtitle;
  final IconData icon;
  final Color color;

  const StatCard({
    super.key,
    required this.title,
    required this.value,
    this.subtitle,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                        color: Colors.grey,
                        fontSize: 13,
                        fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(value,
                style: TextStyle(
                    fontSize: 22, fontWeight: FontWeight.bold, color: color)),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle!,
                  style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600)),
            ],
          ],
        ),
      ),
    );
  }
}

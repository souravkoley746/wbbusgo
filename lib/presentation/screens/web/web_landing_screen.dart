import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/stop_arrival_history_service.dart';
import '../../../domain/entities/bus.dart';
import '../../providers/bus_search_provider.dart';
import '../../widgets/bus_route_map_view.dart';
import '../bus_details_screen.dart';
import '../feedback_screen.dart';
import '../live_map_screen.dart';
import '../search_results_screen.dart';

class WebLandingScreen extends StatefulWidget {
  final String sessionId;

  const WebLandingScreen({super.key, required this.sessionId});

  @override
  State<WebLandingScreen> createState() => _WebLandingScreenState();
}

class _WebLandingScreenState extends State<WebLandingScreen> {
  final _fromController = TextEditingController();
  final _toController = TextEditingController();
  final _busNameController = TextEditingController();
  TextEditingController? _sourceTextController;
  TextEditingController? _destTextController;
  TextEditingController? _busNameTextController;
  String? _selectedSource;
  String? _selectedDest;
  String? _selectedBusQuery;
  bool _searchByBusMode = false;
  String _selectedOperatorFilter = 'All';
  int _directoryLimit = 12;
  int _searchResultsLimit = 12;
  Bus? _selectedBus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<BusSearchProvider>();
      if (provider.allBuses.isEmpty || (provider.results.isEmpty && !provider.hasSearched)) {
        provider.loadInitialData();
      }
    });
  }

  @override
  void dispose() {
    _fromController.dispose();
    _toController.dispose();
    _busNameController.dispose();
    super.dispose();
  }

  void _executeInlineSearch(BusSearchProvider searchProvider) {
    setState(() => _searchResultsLimit = 12);
    if (_searchByBusMode) {
      final q = (_busNameTextController?.text.isNotEmpty == true
              ? _busNameTextController!.text
              : (_selectedBusQuery ?? _busNameController.text))
          .trim();
      if (q.isEmpty) {
        searchProvider.clearSearch();
        return;
      }
      searchProvider.searchByQuery(q);
      return;
    }

    final src = (_sourceTextController?.text.isNotEmpty == true
            ? _sourceTextController!.text
            : (_selectedSource ?? _fromController.text))
        .trim();
    final dst = (_destTextController?.text.isNotEmpty == true
            ? _destTextController!.text
            : (_selectedDest ?? _toController.text))
        .trim();

    if (src.isEmpty && dst.isEmpty) {
      searchProvider.clearSearch();
      return;
    }
    searchProvider.search(src, dst);
  }

  void _openFullMapResults(BusSearchProvider searchProvider) {
    if (_searchByBusMode) {
      final q = (_busNameTextController?.text.isNotEmpty == true
              ? _busNameTextController!.text
              : (_selectedBusQuery ?? _busNameController.text))
          .trim();
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SearchResultsScreen(query: q),
        ),
      );
      return;
    }
    final src = (_sourceTextController?.text.isNotEmpty == true
            ? _sourceTextController!.text
            : (_selectedSource ?? _fromController.text))
        .trim();
    final dst = (_destTextController?.text.isNotEmpty == true
            ? _destTextController!.text
            : (_selectedDest ?? _toController.text))
        .trim();

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SearchResultsScreen(
          from: src.isNotEmpty ? src : null,
          to: dst.isNotEmpty ? dst : null,
          query: (src.isEmpty && dst.isEmpty) ? '' : null,
        ),
      ),
    );
  }

  void _clearInlineSearch(BusSearchProvider searchProvider) {
    _sourceTextController?.clear();
    _destTextController?.clear();
    _busNameTextController?.clear();
    _fromController.clear();
    _toController.clear();
    _busNameController.clear();
    _selectedSource = null;
    _selectedDest = null;
    _selectedBusQuery = null;
    setState(() => _searchResultsLimit = 12);
    searchProvider.clearSearch();
  }

  @override
  Widget build(BuildContext context) {
    final searchProvider = context.watch<BusSearchProvider>();
    final displayBuses = searchProvider.results.isNotEmpty
        ? searchProvider.results
        : searchProvider.allBuses;

    if (_selectedBus == null && displayBuses.isNotEmpty) {
      _selectedBus = displayBuses.first;
    } else if (_selectedBus != null &&
        !displayBuses.any((b) => b.id == _selectedBus!.id)) {
      _selectedBus =
          displayBuses.isNotEmpty ? displayBuses.first : null;
    }

    return Scaffold(
      appBar: AppBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  color: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Image.asset(
                    'assets/images/wbbus_go_logo.png',
                    height: 36,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'WBBus Go',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 22),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text('WEB PLATFORM', style: TextStyle(fontSize: 10, color: AppColors.primary, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.feedback_outlined),
            label: const Text('Feedback'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => FeedbackScreen(sessionId: widget.sessionId),
              ),
            ),
          ),
          TextButton.icon(
            icon: const Icon(Icons.policy_outlined),
            label: const Text('Privacy & Rules'),
            onPressed: () => Navigator.of(context).pushNamed('/privacy'),
          ),
          TextButton.icon(
            icon: const Icon(Icons.admin_panel_settings_outlined),
            label: const Text('Admin Dashboard'),
            onPressed: () => Navigator.of(context).pushNamed('/admin'),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            // HERO SECTION
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 32),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [AppColors.primary, AppColors.primary.withValues(alpha: 0.85)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: MaxWidthContainer(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Real-Time Public Transport Platform for West Bengal',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Track live buses, search inter-city & urban routes, view green route polylines, and access real-time arrival estimates across Kolkata, Durgapur, Asansol, Siliguri, and beyond.',
                      style: TextStyle(color: Colors.white70, fontSize: 16),
                    ),
                    const SizedBox(height: 32),

                    // SEARCH BOX CONTAINER WITH MODE TOGGLE
                    Card(
                      elevation: 8,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ChoiceChip(
                                  showCheckmark: false,
                                  avatar: Icon(Icons.alt_route_rounded,
                                      size: 16,
                                      color: !_searchByBusMode ? Colors.white : AppColors.primary),
                                  label: Text(
                                    'Route Search (From → To)',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: !_searchByBusMode
                                          ? Colors.white
                                          : Theme.of(context).colorScheme.onSurface,
                                    ),
                                  ),
                                  selected: !_searchByBusMode,
                                  selectedColor: AppColors.primary,
                                  onSelected: (_) => setState(() => _searchByBusMode = false),
                                ),
                                ChoiceChip(
                                  showCheckmark: false,
                                  avatar: Icon(Icons.directions_bus_rounded,
                                      size: 16,
                                      color: _searchByBusMode ? Colors.white : AppColors.primary),
                                  label: Text(
                                    'Search by Bus Name',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: _searchByBusMode
                                          ? Colors.white
                                          : Theme.of(context).colorScheme.onSurface,
                                    ),
                                  ),
                                  selected: _searchByBusMode,
                                  selectedColor: AppColors.primary,
                                  onSelected: (_) => setState(() => _searchByBusMode = true),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 240),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              child: LayoutBuilder(
                                key: ValueKey(_searchByBusMode),
                                builder: (context, constraints) {
                                  final isWide = constraints.maxWidth >= 768;

                                  final fromField = Autocomplete<String>(
                                    optionsBuilder: (textEditingValue) =>
                                        searchProvider.suggestPlaces(textEditingValue.text),
                                    onSelected: (val) {
                                      _selectedSource = val;
                                      _sourceTextController?.text = val;
                                    },
                                    fieldViewBuilder: (context, controller, focusNode, onEditingComplete) {
                                      _sourceTextController = controller;
                                      return TextField(
                                        controller: controller,
                                        focusNode: focusNode,
                                        onChanged: (val) => _selectedSource = val,
                                        onSubmitted: (_) => _executeInlineSearch(searchProvider),
                                        decoration: const InputDecoration(
                                          labelText: 'From (Source Stop / City)',
                                          prefixIcon: Icon(Icons.trip_origin, color: Colors.green),
                                          border: OutlineInputBorder(),
                                        ),
                                      );
                                    },
                                  );

                                  final toField = Autocomplete<String>(
                                    optionsBuilder: (textEditingValue) =>
                                        searchProvider.suggestPlaces(textEditingValue.text),
                                    onSelected: (val) {
                                      _selectedDest = val;
                                      _destTextController?.text = val;
                                    },
                                    fieldViewBuilder: (context, controller, focusNode, onEditingComplete) {
                                      _destTextController = controller;
                                      return TextField(
                                        controller: controller,
                                        focusNode: focusNode,
                                        onChanged: (val) => _selectedDest = val,
                                        onSubmitted: (_) => _executeInlineSearch(searchProvider),
                                        decoration: const InputDecoration(
                                          labelText: 'To (Destination Stop / City)',
                                          prefixIcon: Icon(Icons.location_on, color: Colors.red),
                                          border: OutlineInputBorder(),
                                        ),
                                      );
                                    },
                                  );

                                  final busNameField = Autocomplete<String>(
                                    optionsBuilder: (textEditingValue) =>
                                        searchProvider.suggestBusNames(textEditingValue.text),
                                    onSelected: (val) {
                                      _selectedBusQuery = val;
                                      _busNameTextController?.text = val;
                                      _executeInlineSearch(searchProvider);
                                    },
                                    fieldViewBuilder: (context, controller, focusNode, onEditingComplete) {
                                      _busNameTextController = controller;
                                      return TextField(
                                        controller: controller,
                                        focusNode: focusNode,
                                        onChanged: (val) => _selectedBusQuery = val,
                                        onSubmitted: (_) => _executeInlineSearch(searchProvider),
                                        decoration: const InputDecoration(
                                          labelText: 'Enter Bus Name, Route Code or Registration (e.g. NATIONAL, S-12)',
                                          prefixIcon: Icon(Icons.directions_bus_rounded, color: AppColors.primary),
                                          border: OutlineInputBorder(),
                                        ),
                                      );
                                    },
                                  );

                                  final searchBtn = ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primary,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                                    ),
                                    onPressed: () => _executeInlineSearch(searchProvider),
                                    icon: const Icon(Icons.search),
                                    label: const Text('Search Buses', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                                  );

                                  final mapBtn = ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.googleMapsGreen,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                                    ),
                                    onPressed: () => _openFullMapResults(searchProvider),
                                    icon: const Icon(Icons.map),
                                    label: const Text('Full Map', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                                  );

                                  if (_searchByBusMode) {
                                    if (isWide) {
                                      return Row(
                                        children: [
                                          Expanded(child: busNameField),
                                          const SizedBox(width: 12),
                                          searchBtn,
                                          const SizedBox(width: 8),
                                          mapBtn,
                                        ],
                                      );
                                    }
                                    return Column(
                                      children: [
                                        busNameField,
                                        const SizedBox(height: 14),
                                        Row(
                                          children: [
                                            Expanded(child: searchBtn),
                                            const SizedBox(width: 8),
                                            Expanded(child: mapBtn),
                                          ],
                                        ),
                                      ],
                                    );
                                  }

                                  if (isWide) {
                                    return Row(
                                      children: [
                                        Expanded(child: fromField),
                                        const SizedBox(width: 16),
                                        Expanded(child: toField),
                                        const SizedBox(width: 12),
                                        searchBtn,
                                        const SizedBox(width: 8),
                                        mapBtn,
                                      ],
                                    );
                                  } else {
                                    return Column(
                                      children: [
                                        fromField,
                                        const SizedBox(height: 12),
                                        toField,
                                        const SizedBox(height: 16),
                                        Row(
                                          children: [
                                            Expanded(child: searchBtn),
                                            const SizedBox(width: 8),
                                            Expanded(child: mapBtn),
                                          ],
                                        ),
                                      ],
                                    );
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // MAIN CONTENT SECTION
            Padding(
              padding: const EdgeInsets.all(32),
              child: MaxWidthContainer(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // SECTION 1: INLINE SEARCH RESULTS (shown immediately below search bar)
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      switchInCurve: Curves.easeOutCubic,
                      child: searchProvider.hasSearched
                          ? Column(
                              key: ValueKey('search_${searchProvider.fromQuery}_${searchProvider.toQuery}_${searchProvider.results.length}'),
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 12,
                                  runSpacing: 8,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          icon: const Icon(Icons.arrow_back_rounded),
                                          tooltip: 'Back to All Routes',
                                          onPressed: () => _clearInlineSearch(searchProvider),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Search Results (${searchProvider.results.length} buses)',
                                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                                        ),
                                      ],
                                    ),
                                    TextButton.icon(
                                      icon: const Icon(Icons.close_rounded, size: 18),
                                      label: const Text('Clear Search'),
                                      onPressed: () => _clearInlineSearch(searchProvider),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                if (searchProvider.isLoading)
                                  const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
                                else if (searchProvider.results.isEmpty)
                                  Card(
                                    child: Padding(
                                      padding: const EdgeInsets.all(24),
                                      child: Row(
                                        children: [
                                          const Icon(Icons.info_outline, color: AppColors.primary),
                                          const SizedBox(width: 12),
                                          const Expanded(
                                            child: Text('No matching buses found for this search. Try another stop or bus name.'),
                                          ),
                                          TextButton(
                                            onPressed: () => _clearInlineSearch(searchProvider),
                                            child: const Text('Back'),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                else ...[
                                  Container(
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: Colors.grey.shade200),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.04),
                                          blurRadius: 10,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: ListView.separated(
                                      shrinkWrap: true,
                                      physics: const NeverScrollableScrollPhysics(),
                                      padding: const EdgeInsets.all(10),
                                      itemCount: searchProvider.results.length > _searchResultsLimit
                                          ? _searchResultsLimit
                                          : searchProvider.results.length,
                                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                                      itemBuilder: (context, index) => _buildSearchRow(
                                        searchProvider.results[index],
                                        fromQuery: searchProvider.fromQuery,
                                        toQuery: searchProvider.toQuery,
                                      ),
                                    ),
                                  ),
                                  if (searchProvider.results.length > _searchResultsLimit) ...[
                                    const SizedBox(height: 16),
                                    Center(
                                      child: OutlinedButton.icon(
                                        icon: const Icon(Icons.expand_more_rounded),
                                        label: Text('Show More (${searchProvider.results.length - _searchResultsLimit} remaining)'),
                                        onPressed: () => setState(() => _searchResultsLimit += 12),
                                      ),
                                    ),
                                  ],
                                ],
                                const SizedBox(height: 36),
                                const Divider(),
                                const SizedBox(height: 24),
                              ],
                            )
                          : const SizedBox.shrink(),
                    ),

                    // SECTION 2: INTERACTIVE ROUTE & MAP PREVIEW
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 6,
                      children: [
                        const Text(
                          'Live Route Map Preview',
                          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Showing ${displayBuses.length} bus routes',
                          style: const TextStyle(color: Colors.grey),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    if (searchProvider.isLoading && displayBuses.isEmpty)
                      const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
                    else if (displayBuses.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(child: Text('No matching bus routes found. Try searching for Kolkata, Durgapur, Asansol, or Siliguri.')),
                        ),
                      )
                    else ...[
                      // INTERACTIVE FULL-WIDTH GOOGLE MAPS TRANSIT GREEN ROUTE VIEWER
                      Container(
                        height: 520,
                        margin: const EdgeInsets.only(bottom: 28),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.grey.shade300),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.06),
                              blurRadius: 14,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: _selectedBus != null
                            ? BusRouteMapView(
                                bus: _selectedBus!,
                                alternativeBuses: displayBuses.take(20).toList(),
                                onSelectBus: (b) => setState(() => _selectedBus = b),
                              )
                            : const Center(child: Text('Select a bus to preview route')),
                      ),
                      const SizedBox(height: 36),
                      const Divider(),
                      const SizedBox(height: 24),
                      // SECTION 3: SEPARATE OPERATOR-FILTERED & PAGINATED BUS DIRECTORY
                      ..._buildDirectorySection(searchProvider.allBuses),
                    ],

                    const SizedBox(height: 48),

                    // FOOTER & ABOUT SECTION
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF1A1D24)
                            : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 24,
                        runSpacing: 16,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 460),
                            child: const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('WBBus Go Platform', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                SizedBox(height: 4),
                                Text('Crowdsourced real-time bus tracking and transport intelligence for West Bengal.', style: TextStyle(color: Colors.grey, fontSize: 13)),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Support Email: techveda68@gmail.com', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                              const Text('© 2026 WBBus Go • All Rights Reserved (Copying Prohibited)', style: TextStyle(color: Colors.grey, fontSize: 12)),
                              const SizedBox(height: 4),
                              InkWell(
                                onTap: () => Navigator.of(context).pushNamed('/privacy'),
                                child: const Text(
                                  'Privacy Policy & Platform Rules',
                                  style: TextStyle(
                                    color: AppColors.primary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildDirectorySection(List<Bus> allBuses) {
    final filtered = _selectedOperatorFilter == 'All'
        ? allBuses
        : allBuses.where((b) {
            final op = b.operator.toUpperCase();
            final nm = b.name.toUpperCase();
            final bt = (b.busType ?? '').toUpperCase();
            if (_selectedOperatorFilter == 'Private') {
              return op.contains('PRIVATE') || bt.contains('PRIVATE');
            }
            return op.contains(_selectedOperatorFilter) || nm.contains(_selectedOperatorFilter);
          }).toList();

    final visible = filtered.take(_directoryLimit).toList();
    const categories = ['All', 'WBTC', 'SBSTC', 'NBSTC', 'Private'];

    return [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 10,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Browse Bus Services by Operator',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              Text(
                'Showing ${visible.length} of ${filtered.length} buses',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final cat in categories)
                ChoiceChip(
                  showCheckmark: false,
                  label: Text(cat),
                  selected: _selectedOperatorFilter == cat,
                  selectedColor: AppColors.primary,
                  labelStyle: TextStyle(
                    color: _selectedOperatorFilter == cat
                        ? Colors.white
                        : Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) => setState(() {
                    _selectedOperatorFilter = cat;
                    _directoryLimit = 12;
                  }),
                ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 16),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: GridView.builder(
          key: ValueKey('${_selectedOperatorFilter}_${visible.length}'),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 420,
            mainAxisExtent: 220,
            crossAxisSpacing: 16,
            mainAxisSpacing: 16,
          ),
          itemCount: visible.length,
          itemBuilder: (context, index) => _buildBusCard(visible[index]),
        ),
      ),
      if (filtered.length > _directoryLimit) ...[
        const SizedBox(height: 20),
        Center(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.expand_more_rounded),
            label: Text('Load 12 More (${filtered.length - _directoryLimit} remaining)'),
            onPressed: () => setState(() => _directoryLimit += 12),
          ),
        ),
      ],
    ];
  }

  Widget _buildSearchRow(
    Bus bus, {
    String? fromQuery,
    String? toQuery,
  }) {
    final isSelected = _selectedBus?.id == bus.id;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final seg = StopArrivalHistoryService.getSegmentTiming(
      bus,
      fromQuery: fromQuery,
      toQuery: toQuery,
    );
    final timeBadgeText = (seg.fromTime != '--:--' && seg.toTime != '--:--')
        ? '${seg.fromTime} → ${seg.toTime}'
        : (seg.fromTime != '--:--' ? seg.fromTime : '');
    final titleColor = isSelected ? Colors.black87 : onSurface;
    final subtitleColor = isSelected
        ? Colors.grey.shade800
        : (isDark ? Colors.grey.shade400 : Colors.grey.shade700);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: isSelected
            ? AppColors.googleMapsGreenLight
            : Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isSelected
              ? AppColors.googleMapsGreen
              : (isDark ? Colors.grey.shade800 : Colors.grey.shade200),
          width: isSelected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _selectedBus = bus),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: isSelected
                        ? AppColors.googleMapsGreen
                        : (isDark ? Colors.grey.shade800 : Colors.grey.shade200),
                    child: Icon(
                      Icons.directions_bus,
                      size: 16,
                      color: isSelected ? Colors.white : onSurface,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bus.name,
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: titleColor),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${bus.source} → ${bus.destination}',
                          style: TextStyle(fontSize: 12.5, color: subtitleColor),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (seg.isSubSegment) ...[
                          const SizedBox(height: 3),
                          Text(
                            '${seg.fromName} (${seg.fromTime}) → ${seg.toName} (${seg.toTime})',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isSelected ? AppColors.googleMapsGreenDark : AppColors.primary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (timeBadgeText.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? Colors.white.withValues(alpha: 0.78)
                            : (isDark ? Colors.grey.shade800 : Colors.grey.shade100),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        timeBadgeText,
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: titleColor),
                      ),
                    ),
                  Icon(
                    isSelected ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                    color: titleColor,
                  ),
                ],
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: isSelected
                    ? Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.black87,
                                  side: BorderSide(color: Colors.grey.shade600),
                                ),
                                icon: const Icon(Icons.info_outline, size: 16),
                                label: const Text('Details'),
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(builder: (_) => BusDetailsScreen(busId: bus.id)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.googleMapsGreen,
                                  foregroundColor: Colors.white,
                                ),
                                icon: const Icon(Icons.map, size: 16),
                                label: const Text('Green Route'),
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(builder: (_) => LiveMapScreen(bus: bus)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBusCard(Bus bus) {
    final isSelected = _selectedBus?.id == bus.id;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: isSelected ? Border.all(color: AppColors.googleMapsGreen, width: 2) : null,
      ),
      child: Card(
        elevation: isSelected ? 6 : 2,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _selectedBus = bus),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.directions_bus, color: AppColors.primary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            bus.name,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${bus.busType ?? 'NON AC'} • ${bus.routeStops.length} stops',
                            style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 20),
                Row(
                  children: [
                    const Icon(Icons.circle, color: Colors.green, size: 10),
                    const SizedBox(width: 6),
                    Expanded(child: Text(bus.source, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis)),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.location_on, color: Colors.red, size: 10),
                    const SizedBox(width: 6),
                    Expanded(child: Text(bus.destination, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis)),
                  ],
                ),
                const Spacer(),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.info_outline, size: 16),
                        label: const Text('Details'),
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => BusDetailsScreen(busId: bus.id)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.googleMapsGreen,
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.map, size: 16),
                        label: const Text('Green Route'),
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => LiveMapScreen(bus: bus)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class MaxWidthContainer extends StatelessWidget {
  final Widget child;
  const MaxWidthContainer({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: child,
      ),
    );
  }
}

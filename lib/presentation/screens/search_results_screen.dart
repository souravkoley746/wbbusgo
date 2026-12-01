import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../domain/entities/bus.dart';
import '../providers/bus_search_provider.dart';
import '../widgets/bus_card.dart';
import '../widgets/bus_route_map_view.dart';
import 'bus_details_screen.dart';

class SearchResultsScreen extends StatefulWidget {
  /// Route search mode: provide both.
  final String? from;
  final String? to;

  /// General query mode (bus name / reg no / operator / agency /
  /// intermediate stop): provide this instead.
  final String? query;

  const SearchResultsScreen({super.key, this.from, this.to, this.query})
      : assert(
          (from != null && to != null) || query != null,
          'Provide either from+to for a route search, or query for a general search.',
        );

  @override
  State<SearchResultsScreen> createState() => _SearchResultsScreenState();
}

class _SearchResultsScreenState extends State<SearchResultsScreen> {
  Bus? _selectedBus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<BusSearchProvider>();
      if (widget.query != null) {
        provider.searchByQuery(widget.query!);
      } else {
        provider.search(widget.from!, widget.to!);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<BusSearchProvider>();
    final title = widget.query != null
        ? 'Results for "${widget.query}"'
        : '${widget.from} → ${widget.to}';

    // Auto-select the first matching bus if none is selected yet
    if (_selectedBus == null && provider.results.isNotEmpty) {
      _selectedBus = provider.results.first;
    } else if (_selectedBus != null && !provider.results.any((b) => b.id == _selectedBus!.id)) {
      _selectedBus = provider.results.isNotEmpty ? provider.results.first : null;
    }

    return Scaffold(
      backgroundColor: AppColors.bgLight,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).canPop()
              ? Navigator.of(context).pop()
              : Navigator.of(context).pushReplacementNamed('/'),
        ),
        title: Text(title),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      body: provider.isLoading
          ? const Center(child: CircularProgressIndicator())
          : provider.results.isEmpty
              ? _buildEmptyState()
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final isDesktop = constraints.maxWidth >= 850;
                    if (isDesktop) {
                      return _buildDesktopLayout(provider.results);
                    } else {
                      return _buildMobileLayout(provider.results);
                    }
                  },
                ),
    );
  }

  Widget _buildEmptyState() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.directions_bus_outlined, size: 48, color: Colors.grey),
            SizedBox(height: 16),
            Text(
              'No buses found.\nTry a nearby major stop, the operator name, or part of a registration number.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: Colors.black87),
            ),
          ],
        ),
      ),
    );
  }

  /// Responsive Desktop / Web Layout: Split View
  /// Left side: Bus options and transit details
  /// Right side: Full-height Google Maps-style Green Route Map
  Widget _buildDesktopLayout(List<Bus> buses) {
    return Row(
      children: [
        // Left Panel: Search Results List
        SizedBox(
          width: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                color: Colors.white,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${buses.length} Bus ${buses.length == 1 ? "Option" : "Options"} Found',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    const Row(
                      children: [
                        Icon(Icons.circle, size: 10, color: AppColors.googleMapsGreen),
                        SizedBox(width: 4),
                        Text(
                          'Road Network Active',
                          style: TextStyle(fontSize: 11, color: AppColors.googleMapsGreenDark, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: buses.length,
                  itemBuilder: (context, index) {
                    final bus = buses[index];
                    final isSelected = _selectedBus?.id == bus.id;
                    return Container(
                      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: isSelected ? AppColors.googleMapsGreenLight : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSelected ? AppColors.googleMapsGreen : Colors.grey.shade300,
                          width: isSelected ? 2 : 1,
                        ),
                      ),
                      child: BusCard(
                        bus: bus,
                        fromQuery: widget.from,
                        toQuery: widget.to,
                        onTap: () {
                          setState(() => _selectedBus = bus);
                        },
                        onDetailsTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => BusDetailsScreen(busId: bus.id),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        const VerticalDivider(width: 1),
        // Right Panel: Google Maps Transit Route Map
        Expanded(
          child: _selectedBus != null
              ? BusRouteMapView(
                  bus: _selectedBus!,
                  alternativeBuses: buses,
                  onSelectBus: (bus) => setState(() => _selectedBus = bus),
                )
              : const Center(child: Text('Select a bus to preview route')),
        ),
      ],
    );
  }

  /// Responsive Mobile Layout:
  /// Top: Google Maps-style Green Route Map (~280px)
  /// Bottom: Selectable list of buses
  Widget _buildMobileLayout(List<Bus> buses) {
    return Column(
      children: [
        // Top: Interactive Green Line Route Map
        if (_selectedBus != null)
          SizedBox(
            height: 280,
            child: BusRouteMapView(
              bus: _selectedBus!,
              alternativeBuses: buses,
              onSelectBus: (bus) => setState(() => _selectedBus = bus),
            ),
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: Colors.white,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Available Buses (${buses.length})',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              Text(
                'Tap to highlight route in Green',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 11),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 6),
            itemCount: buses.length,
            itemBuilder: (context, index) {
              final bus = buses[index];
              final isSelected = _selectedBus?.id == bus.id;
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: isSelected
                      ? Border.all(color: AppColors.googleMapsGreen, width: 2)
                      : null,
                ),
                child: BusCard(
                  bus: bus,
                  onTap: () {
                    setState(() => _selectedBus = bus);
                  },
                  onDetailsTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => BusDetailsScreen(busId: bus.id),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../core/app_state_controller.dart';
import '../../models/parking_lot_model.dart';
import '../../models/parking_slot_model.dart';
import '../../services/parking_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/booking_bottom_sheet.dart';
import '../../widgets/cad_floorplan_widgets.dart';
import '../../widgets/parking_seed_data.dart';

/// Displays an interactive 24-bay dark Architectural CAD Floorplan ("LOT-01")
/// backed by real-time Firebase Realtime Database updates via [ParkingService].
class SlotMapScreen extends StatefulWidget {
  /// Target parking lot identifier (for example, `lot_01`).
  final String lotId;

  /// Optional parking lot metadata for header details and pricing.
  final ParkingLotModel? lot;

  /// Optional injected [ParkingService] instance.
  final ParkingService? parkingService;

  /// Whether Firebase Realtime Database is initialized on this device.
  final bool firebaseAvailable;

  /// Whether opening an empty RTDB `live_slots/{lotId}` node automatically seeds 24 bays.
  final bool autoSeedWhenEmpty;

  /// Creates a [SlotMapScreen].
  const SlotMapScreen({
    super.key,
    required this.lotId,
    this.lot,
    this.parkingService,
    this.firebaseAvailable = true,
    this.autoSeedWhenEmpty = true,
  });

  @override
  State<SlotMapScreen> createState() => _SlotMapScreenState();
}

class _SlotMapScreenState extends State<SlotMapScreen> {
  SlotType? _selectedTypeFilter;
  String? _selectedSlotId;
  late ParkingService _parkingService;
  Stream<List<ParkingSlotModel>>? _slotsStream;
  final TransformationController _zoomController = TransformationController();
  final Map<String, SlotStatus> _previewSlotOverrides = <String, SlotStatus>{};
  final Set<String> _autoSeedAttempts = <String>{};
  bool _isSeedingSlots = false;

  bool get _useLiveStream =>
      widget.parkingService != null ||
      (widget.firebaseAvailable && Firebase.apps.isNotEmpty);

  String get _rtdbLotId => ParkingService.normalizeLotId(widget.lotId);

  double get _hourlyRate => widget.lot?.pricePerHour ?? 4.50;

  @override
  void initState() {
    super.initState();
    _parkingService = widget.parkingService ?? ParkingService();
    _initStream();
  }

  @override
  void didUpdateWidget(covariant SlotMapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.parkingService != widget.parkingService) {
      _parkingService = widget.parkingService ?? ParkingService();
    }
    if (oldWidget.lotId != widget.lotId ||
        oldWidget.firebaseAvailable != widget.firebaseAvailable ||
        oldWidget.parkingService != widget.parkingService) {
      _initStream();
    }
  }

  @override
  void dispose() {
    _zoomController.dispose();
    super.dispose();
  }

  void _initStream() {
    _slotsStream =
        _useLiveStream ? _parkingService.streamSlots(_rtdbLotId) : null;
  }

  void _reconnectStream() {
    setState(() {
      _slotsStream = _parkingService.streamSlots(_rtdbLotId);
    });
  }

  Future<void> _seedCurrentLot({bool showSnackBar = true}) async {
    if (_isSeedingSlots) {
      return;
    }
    setState(() {
      _isSeedingSlots = true;
    });

    try {
      await _parkingService.seedDefaultSlots(
        lotId: _rtdbLotId,
        lotName: widget.lot?.name,
      );
      if (!mounted) {
        return;
      }
      if (showSnackBar) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Seeded 24 bays in $_rtdbLotId.')),
        );
      }
      _reconnectStream();
    } catch (error) {
      if (!mounted) {
        return;
      }
      if (showSnackBar) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not seed $_rtdbLotId: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSeedingSlots = false;
        });
      }
    }
  }

  void _resetZoom() {
    _zoomController.value = Matrix4.identity();
  }

  void _handleBayTap(ParkingSlotModel slot) {
    if (!slot.isAvailable) {
      return;
    }
    setState(() {
      _selectedSlotId = _selectedSlotId == slot.slotId ? null : slot.slotId;
    });
  }

  void _openBookingForSlot(ParkingSlotModel slot) {
    BookingBottomSheet.show(
      context,
      slot,
      lotId: _rtdbLotId,
      lotName: widget.lot?.name ?? '${_rtdbLotId.toUpperCase()} Smart Parking',
      hourlyRate: _hourlyRate,
      parkingService: widget.parkingService,
      firebaseAvailable: _useLiveStream,
      onReservationCompleted: () {
        if (!mounted) {
          return;
        }
        setState(() {
          _selectedSlotId = null;
        });
      },
    );
  }

  List<ParkingSlotModel> _applyPreviewOverrides(List<ParkingSlotModel> slots) {
    final appState = AppStateScope.maybeOf(context);
    final appOverrides = appState?.previewSlotOverridesForLot(widget.lotId);
    final rtdbOverrides = _rtdbLotId == widget.lotId
        ? null
        : appState?.previewSlotOverridesForLot(_rtdbLotId);
    if (_previewSlotOverrides.isEmpty &&
        (appOverrides == null || appOverrides.isEmpty) &&
        (rtdbOverrides == null || rtdbOverrides.isEmpty)) {
      return slots;
    }
    return slots.map((slot) {
      final override = appOverrides?[slot.slotId] ??
          rtdbOverrides?[slot.slotId] ??
          _previewSlotOverrides[slot.slotId];
      if (override == null) {
        return slot;
      }
      return slot.copyWith(status: override);
    }).toList();
  }

  ParkingSlotModel? _resolveActiveSelection(List<ParkingSlotModel> slots) {
    if (_selectedSlotId == null) {
      return null;
    }
    for (final slot in slots) {
      if (slot.slotId == _selectedSlotId) {
        if (!slot.isAvailable) {
          return null;
        }
        if (_selectedTypeFilter != null && slot.type != _selectedTypeFilter) {
          return null;
        }
        return slot;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AppTheme.darkTheme.copyWith(
        scaffoldBackgroundColor: CadColors.scaffoldBg,
      ),
      child: Scaffold(
        backgroundColor: CadColors.scaffoldBg,
        body: SafeArea(
          child: _useLiveStream
              ? StreamBuilder<List<ParkingSlotModel>>(
                  stream: _slotsStream,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting &&
                        !snapshot.hasData) {
                      return Column(
                        children: [
                          _buildTopHeader(
                            context,
                            slots: const <ParkingSlotModel>[],
                            isLive: true,
                          ),
                          const Expanded(
                            child: Center(
                              child: CircularProgressIndicator(
                                color: CadColors.cyan,
                              ),
                            ),
                          ),
                        ],
                      );
                    }

                    if (snapshot.hasError) {
                      final fallbackSlots = _applyPreviewOverrides(
                        ParkingSeedData.slotsForLot(widget.lotId),
                      );
                      return _buildFloorplanScaffold(
                        context,
                        slots: fallbackSlots,
                        isLive: false,
                        statusNote:
                            'RTDB stream unavailable — showing fallback layout',
                        onRetry: _reconnectStream,
                      );
                    }

                    final liveSlots =
                        snapshot.data ?? const <ParkingSlotModel>[];
                    if (liveSlots.isEmpty) {
                      if (widget.autoSeedWhenEmpty &&
                          !_autoSeedAttempts.contains(_rtdbLotId) &&
                          (Firebase.apps.isNotEmpty ||
                              widget.parkingService != null)) {
                        _autoSeedAttempts.add(_rtdbLotId);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) {
                            _seedCurrentLot(showSnackBar: false);
                          }
                        });
                      }
                      return Column(
                        children: [
                          _buildTopHeader(
                            context,
                            slots: const <ParkingSlotModel>[],
                            isLive: true,
                          ),
                          Expanded(
                            child: _isSeedingSlots
                                ? Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const CircularProgressIndicator(
                                          color: CadColors.cyan,
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          'Initializing 24 IoT bays for $_rtdbLotId...',
                                          style: const TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 12,
                                            color: CadColors.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : _CadEmptyStateView(
                                    lotId: _rtdbLotId,
                                    onRetry: _reconnectStream,
                                    onSeedDefaultSlots: () =>
                                        _seedCurrentLot(showSnackBar: true),
                                  ),
                          ),
                        ],
                      );
                    }

                    return _buildFloorplanScaffold(
                      context,
                      slots: liveSlots,
                      isLive: true,
                    );
                  },
                )
              : _buildFloorplanScaffold(
                  context,
                  slots: _applyPreviewOverrides(
                    ParkingSeedData.slotsForLot(widget.lotId),
                  ),
                  isLive: false,
                ),
        ),
      ),
    );
  }

  Widget _buildFloorplanScaffold(
    BuildContext context, {
    required List<ParkingSlotModel> slots,
    required bool isLive,
    String? statusNote,
    VoidCallback? onRetry,
  }) {
    final activeSelection = _resolveActiveSelection(slots);

    return Column(
      children: [
        _buildTopHeader(
          context,
          slots: slots,
          isLive: isLive,
          statusNote: statusNote,
          onRetry: onRetry,
        ),
        Expanded(
          child: Stack(
            children: [
              const Positioned.fill(
                child: CustomPaint(painter: BlueprintGridPainter()),
              ),
              Positioned.fill(
                child: InteractiveViewer(
                  transformationController: _zoomController,
                  minScale: 0.75,
                  maxScale: 3.5,
                  boundaryMargin: const EdgeInsets.all(64),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: CadFloorplanCanvas(
                          slots: slots,
                          selectedSlotId: activeSelection?.slotId,
                          activeTypeFilter: _selectedTypeFilter,
                          onSelectSlot: _handleBayTap,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        _BottomBookingBar(
          selectedSlot: activeSelection,
          hourlyRate: _hourlyRate,
          onClearSelection: () => setState(() => _selectedSlotId = null),
          onBookSlot: activeSelection == null
              ? null
              : () => _openBookingForSlot(activeSelection),
        ),
      ],
    );
  }

  Widget _buildTopHeader(
    BuildContext context, {
    required List<ParkingSlotModel> slots,
    required bool isLive,
    String? statusNote,
    VoidCallback? onRetry,
  }) {
    final vacantCount = slots.where((s) => s.isAvailable).length;
    final occupiedCount = slots.where((s) => s.isOccupied).length;
    final reservedCount = slots.where((s) => s.isReserved).length;

    final lotTitle =
        widget.lot?.name ?? '${_rtdbLotId.toUpperCase()} • Smart Parking Facility';

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: const BoxDecoration(
        color: CadColors.panelBg,
        border: Border(
          bottom: BorderSide(color: CadColors.borderSubtle, width: 1.2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Row 1: Navigation + LOT-01 Brand + Live RTDB Indicator + Reset Zoom
          Row(
            children: [
              IconButton(
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: CadColors.textStrong,
                ),
                visualDensity: VisualDensity.compact,
              ),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF2563EB), Color(0xFF1D4ED8)],
                  ),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFF60A5FA)),
                ),
                child: const Center(
                  child: Text(
                    'P',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      lotTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: CadColors.textStrong,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${_rtdbLotId.toUpperCase()} • ARCHITECTURAL CAD FLOORPLAN',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10,
                        letterSpacing: 0.6,
                        color: CadColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              _LiveSyncPill(isLive: isLive),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Reset Zoom',
                onPressed: _resetZoom,
                icon: const Icon(
                  Icons.center_focus_strong_outlined,
                  size: 20,
                  color: CadColors.cyan,
                ),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          if (statusNote != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: CadColors.reserved.withAlpha(24),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: CadColors.reserved.withAlpha(110)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: CadColors.reserved,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      statusNote,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: Color(0xFFFDE68A),
                      ),
                    ),
                  ),
                  if (onRetry != null)
                    TextButton(
                      onPressed: onRetry,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: CadColors.cyan,
                      ),
                      child: const Text('Retry'),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),

          // Row 2: Live Summary Counters (Vacant / Occupied / Reserved)
          Row(
            children: [
              Expanded(
                child: _CadKpiCounter(
                  label: 'Vacant',
                  count: vacantCount,
                  color: CadColors.vacant,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _CadKpiCounter(
                  label: 'Occupied',
                  count: occupiedCount,
                  color: CadColors.occupied,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _CadKpiCounter(
                  label: 'Reserved',
                  count: reservedCount,
                  color: CadColors.reserved,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Row 3: Filter Pills (All, Standard, EV 22kW, ADA)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _CadFilterPill(
                  label: 'All',
                  selected: _selectedTypeFilter == null,
                  onTap: () => setState(() => _selectedTypeFilter = null),
                ),
                const SizedBox(width: 6),
                _CadFilterPill(
                  label: 'Standard',
                  icon: Icons.directions_car_filled_outlined,
                  selected: _selectedTypeFilter == SlotType.standard,
                  onTap: () => setState(() {
                    _selectedTypeFilter =
                        _selectedTypeFilter == SlotType.standard
                            ? null
                            : SlotType.standard;
                  }),
                ),
                const SizedBox(width: 6),
                _CadFilterPill(
                  label: 'EV 22kW',
                  icon: Icons.bolt_rounded,
                  iconColor: CadColors.cyan,
                  selected: _selectedTypeFilter == SlotType.evCharging,
                  onTap: () => setState(() {
                    _selectedTypeFilter =
                        _selectedTypeFilter == SlotType.evCharging
                            ? null
                            : SlotType.evCharging;
                  }),
                ),
                const SizedBox(width: 6),
                _CadFilterPill(
                  label: 'ADA',
                  icon: Icons.accessible_rounded,
                  iconColor: CadColors.adaBlue,
                  selected: _selectedTypeFilter == SlotType.disabled,
                  onTap: () => setState(() {
                    _selectedTypeFilter =
                        _selectedTypeFilter == SlotType.disabled
                            ? null
                            : SlotType.disabled;
                  }),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveSyncPill extends StatelessWidget {
  final bool isLive;

  const _LiveSyncPill({required this.isLive});

  @override
  Widget build(BuildContext context) {
    final color = isLive ? CadColors.vacant : CadColors.reserved;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(24),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withAlpha(120)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: color.withAlpha(180), blurRadius: 6)],
            ),
          ),
          const SizedBox(width: 5),
          Text(
            isLive ? 'LIVE' : 'SEED',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
              color: isLive
                  ? const Color(0xFFBBF7D0)
                  : const Color(0xFFFDE68A),
            ),
          ),
        ],
      ),
    );
  }
}

class _CadKpiCounter extends StatelessWidget {
  final String label;
  final int count;
  final Color color;

  const _CadKpiCounter({
    required this.label,
    required this.count,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: CadColors.panelInset,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: CadColors.borderSubtle),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: CadColors.textMuted,
                ),
              ),
            ],
          ),
          Text(
            '$count',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _CadFilterPill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color? iconColor;
  final bool selected;
  final VoidCallback onTap;

  const _CadFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? CadColors.cyan.withAlpha(32)
          : CadColors.panelInset,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? CadColors.cyan : CadColors.borderBright,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 14,
                  color: selected
                      ? CadColors.cyan
                      : (iconColor ?? CadColors.textMuted),
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? CadColors.cyan : CadColors.textStrong,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomBookingBar extends StatelessWidget {
  final ParkingSlotModel? selectedSlot;
  final double hourlyRate;
  final VoidCallback onClearSelection;
  final VoidCallback? onBookSlot;

  const _BottomBookingBar({
    required this.selectedSlot,
    required this.hourlyRate,
    required this.onClearSelection,
    required this.onBookSlot,
  });

  @override
  Widget build(BuildContext context) {
    final slot = selectedSlot;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: CadColors.panelBg,
        border: Border(
          top: BorderSide(
            color: slot != null ? CadColors.cyan.withAlpha(140) : CadColors.borderSubtle,
            width: 1.4,
          ),
        ),
      ),
      child: slot == null
          ? const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.touch_app_rounded,
                  size: 16,
                  color: CadColors.vacant,
                ),
                SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'TAP ANY GREEN VACANT BAY TO SELECT • PINCH TO ZOOM',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      letterSpacing: 0.5,
                      color: CadColors.textMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            )
          : Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: CadColors.accentBlue.withAlpha(38),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: CadColors.cyan),
                  ),
                  child: Text(
                    slot.slotId,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      color: CadColors.textStrong,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _typeIcon(slot.type),
                            size: 15,
                            color: CadColors.cyan,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              _typeLabel(slot.type),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: CadColors.textStrong,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '\$${hourlyRate.toStringAsFixed(2)}/hr • Ready to reserve',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11.5,
                          color: CadColors.vacant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Clear Selection',
                  onPressed: onClearSelection,
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: CadColors.textMuted,
                  ),
                ),
                const SizedBox(width: 4),
                FilledButton.icon(
                  onPressed: onBookSlot,
                  style: FilledButton.styleFrom(
                    backgroundColor: CadColors.vacant,
                    foregroundColor: const Color(0xFF052E16),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.event_available_rounded, size: 18),
                  label: const Text(
                    'Book Slot',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
    );
  }

  static IconData _typeIcon(SlotType type) {
    switch (type) {
      case SlotType.standard:
        return Icons.directions_car_filled_outlined;
      case SlotType.disabled:
        return Icons.accessible_rounded;
      case SlotType.evCharging:
        return Icons.bolt_rounded;
    }
  }

  static String _typeLabel(SlotType type) {
    switch (type) {
      case SlotType.standard:
        return 'Standard Bay';
      case SlotType.disabled:
        return 'ADA Accessible';
      case SlotType.evCharging:
        return 'EV 22kW Bay';
    }
  }
}

class _CadEmptyStateView extends StatelessWidget {
  final String lotId;
  final VoidCallback onRetry;
  final Future<void> Function()? onSeedDefaultSlots;

  const _CadEmptyStateView({
    required this.lotId,
    required this.onRetry,
    this.onSeedDefaultSlots,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: CadColors.panelBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: CadColors.borderBright),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.sensors_off_rounded,
                  size: 36,
                  color: CadColors.cyan,
                ),
                const SizedBox(height: 12),
                const Text(
                  'No Live Bays Detected',
                  style: TextStyle(
                    color: CadColors.textStrong,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'No live bays found at live_slots/$lotId. Click "Reset All Bays" in the IoT Simulator to seed the 24 bays.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    color: CadColors.textMuted,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: onRetry,
                  style: FilledButton.styleFrom(
                    backgroundColor: CadColors.accentBlue,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Retry'),
                ),
                if (onSeedDefaultSlots != null) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: onSeedDefaultSlots,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: CadColors.cyan,
                      side: const BorderSide(color: CadColors.cyan),
                    ),
                    icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                    label: Text('Seed 24 Bays ($lotId)'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

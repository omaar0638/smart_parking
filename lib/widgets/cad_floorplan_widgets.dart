import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/parking_slot_model.dart';
import 'app_theme.dart';

/// Carbon Black Architectural CAD palette for **Parq** ("LOT-01").
class CadColors {
  CadColors._();

  static const Color scaffoldBg = AppTheme.darkBackground;
  static const Color panelBg = AppTheme.darkSurface;
  static const Color panelInset = Color(0xFF0E0E10);
  static const Color asphalt = Color(0xFF121215);
  static const Color zoneSurface = Color(0xFF101012);
  static const Color bayBg = AppTheme.darkSurface;
  static const Color borderSubtle = AppTheme.darkHairline;
  static const Color borderBright = Color(0xFF3F3F46);

  static const Color vacant = AppTheme.availableColor;
  static const Color occupied = AppTheme.occupiedColor;
  static const Color reserved = AppTheme.reservedColor;
  static const Color maintenance = AppTheme.maintenanceColor;

  static const Color cyan = Color(0xFF38BDF8);
  static const Color accentBlue = Color(0xFFF5F5F5);
  static const Color adaBlue = Color(0xFF60A5FA);
  static const Color laneYellow = Color(0xFFEAB308);

  static const Color textStrong = AppTheme.darkTextPrimary;
  static const Color textMuted = AppTheme.darkTextSecondary;
}

/// Physical facing direction of an architectural parking stall relative to its driving lane.
enum BayOrientation {
  south,
  north,
  east,
  west,
}

/// Deterministic 24-bay architectural zone partitioning matching `assignSlotsToZones`
/// in `iot_simulator/index.html`.
class CadZoneLayout {
  final List<ParkingSlotModel> top;
  final List<ParkingSlotModel> rightCol;
  final List<ParkingSlotModel> leftAda;
  final List<ParkingSlotModel> islandNorth;
  final List<ParkingSlotModel> islandSouth;
  final List<ParkingSlotModel> bottom;

  const CadZoneLayout({
    required this.top,
    required this.rightCol,
    required this.leftAda,
    required this.islandNorth,
    required this.islandSouth,
    required this.bottom,
  });

  /// Partitions [slots] into the 6 architectural zones of LOT-01.
  factory CadZoneLayout.fromSlots(List<ParkingSlotModel> slots) {
    final sorted = List<ParkingSlotModel>.from(slots)
      ..sort((a, b) => ParkingSlotModel.compareSlotIds(a.slotId, b.slotId));

    final remaining = <ParkingSlotModel>[...sorted];
    final leftAda = <ParkingSlotModel>[];
    final islandNorth = <ParkingSlotModel>[];
    final islandSouth = <ParkingSlotModel>[];
    final top = <ParkingSlotModel>[];
    final rightCol = <ParkingSlotModel>[];
    final bottom = <ParkingSlotModel>[];

    // 1. Place ADA (disabled) slots into West ADA column (capacity 2).
    remaining.removeWhere((slot) {
      if (leftAda.length < 2 && slot.type == SlotType.disabled) {
        leftAda.add(slot);
        return true;
      }
      return false;
    });

    // 2. Place EV charging slots into central double-sided island (capacity 3 + 3).
    remaining.removeWhere((slot) {
      if (islandNorth.length + islandSouth.length < 6 &&
          slot.type == SlotType.evCharging) {
        if (islandNorth.length < 3) {
          islandNorth.add(slot);
        } else {
          islandSouth.add(slot);
        }
        return true;
      }
      return false;
    });

    // 3. Distribute remaining slots sequentially across North -> East -> open central -> South.
    for (final slot in remaining) {
      if (top.length < 6) {
        top.add(slot);
      } else if (rightCol.length < 4) {
        rightCol.add(slot);
      } else if (leftAda.length < 2) {
        leftAda.add(slot);
      } else if (islandNorth.length < 3) {
        islandNorth.add(slot);
      } else if (islandSouth.length < 3) {
        islandSouth.add(slot);
      } else if (bottom.length < 6) {
        bottom.add(slot);
      } else if (top.length <= bottom.length) {
        top.add(slot);
      } else {
        bottom.add(slot);
      }
    }

    return CadZoneLayout(
      top: top,
      rightCol: rightCol,
      leftAda: leftAda,
      islandNorth: islandNorth,
      islandSouth: islandSouth,
      bottom: bottom,
    );
  }
}

/// Paints the subtle minor (`20px`) and major (`100px`) cyan architectural blueprint grid.
class BlueprintGridPainter extends CustomPainter {
  static final Paint _bgPaint = Paint()..color = CadColors.scaffoldBg;
  static final Paint _minorPaint = Paint()
    ..color = CadColors.cyan.withAlpha(11)
    ..strokeWidth = 1;
  static final Paint _majorPaint = Paint()
    ..color = CadColors.cyan.withAlpha(22)
    ..strokeWidth = 1;

  const BlueprintGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, _bgPaint);

    const minorStep = 20.0;
    const majorStep = 100.0;

    for (double x = 0; x <= size.width; x += minorStep) {
      final isMajor = (x % majorStep).abs() < 0.01;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        isMajor ? _majorPaint : _minorPaint,
      );
    }

    for (double y = 0; y <= size.height; y += minorStep) {
      final isMajor = (y % majorStep).abs() < 0.01;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        isMajor ? _majorPaint : _minorPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant BlueprintGridPainter oldDelegate) => false;
}

/// Top-down wireframe vehicle graphic rendered inside occupied and reserved CAD bays.
class CadTopDownCar extends StatelessWidget {
  final SlotStatus status;
  final BayOrientation orientation;

  const CadTopDownCar({
    super.key,
    required this.status,
    required this.orientation,
  });

  @override
  Widget build(BuildContext context) {
    final quarterTurns = switch (orientation) {
      BayOrientation.south => 0,
      BayOrientation.west => 1,
      BayOrientation.north => 2,
      BayOrientation.east => 3,
    };

    final isHorizontal = orientation == BayOrientation.east ||
        orientation == BayOrientation.west;
    final width = isHorizontal ? 54.0 : 40.0;
    final height = isHorizontal ? 32.0 : 64.0;

    return SizedBox(
      width: width,
      height: height,
      child: RotatedBox(
        quarterTurns: quarterTurns,
        child: CustomPaint(
          size: const Size(40, 64),
          painter: _TopDownCarPainter(isReserved: status == SlotStatus.reserved),
        ),
      ),
    );
  }
}

class _TopDownCarPainter extends CustomPainter {
  final bool isReserved;

  const _TopDownCarPainter({required this.isReserved});

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 100.0;
    final sy = size.height / 180.0;
    canvas.save();
    canvas.scale(sx, sy);

    final chassisFill = Paint()..color = const Color(0xDB141416);
    final chassisStroke = Paint()
      ..color = isReserved ? CadColors.reserved : const Color(0xFF94A3B8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4;

    // Side mirrors
    final leftMirror = RRect.fromRectAndRadius(
      const Rect.fromLTWH(8, 48, 8, 14),
      const Radius.circular(2),
    );
    final rightMirror = RRect.fromRectAndRadius(
      const Rect.fromLTWH(84, 48, 8, 14),
      const Radius.circular(2),
    );
    canvas.drawRRect(leftMirror, chassisFill);
    canvas.drawRRect(leftMirror, chassisStroke);
    canvas.drawRRect(rightMirror, chassisFill);
    canvas.drawRRect(rightMirror, chassisStroke);

    // Main body chassis
    final body = RRect.fromRectAndRadius(
      const Rect.fromLTWH(14, 8, 72, 164),
      const Radius.circular(20),
    );
    canvas.drawRRect(body, chassisFill);
    canvas.drawRRect(body, chassisStroke);

    // Front & rear windshields
    final glassFill = Paint()
      ..color = isReserved
          ? CadColors.reserved.withAlpha(38)
          : CadColors.cyan.withAlpha(36);
    final glassStroke = Paint()
      ..color = isReserved
          ? CadColors.reserved.withAlpha(185)
          : const Color(0xFF64748B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;

    final frontGlass = Path()
      ..moveTo(22, 44)
      ..cubicTo(32, 34, 68, 34, 78, 44)
      ..lineTo(73, 70)
      ..cubicTo(62, 66, 38, 66, 27, 70)
      ..close();
    canvas.drawPath(frontGlass, glassFill);
    canvas.drawPath(frontGlass, glassStroke);

    final rearGlass = Path()
      ..moveTo(27, 124)
      ..cubicTo(38, 128, 62, 128, 73, 124)
      ..lineTo(77, 146)
      ..cubicTo(67, 154, 33, 154, 23, 146)
      ..close();
    canvas.drawPath(rearGlass, glassFill);
    canvas.drawPath(rearGlass, glassStroke);

    // Roof cabin + hood details
    final roof = RRect.fromRectAndRadius(
      const Rect.fromLTWH(24, 70, 52, 54),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      roof,
      Paint()..color = const Color(0x8C1E293B),
    );
    final linePaint = Paint()
      ..color = const Color(0xFF64748B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawRRect(roof, linePaint);
    canvas.drawLine(const Offset(25, 26), const Offset(75, 26), linePaint);
    canvas.drawLine(const Offset(50, 14), const Offset(50, 38), linePaint);

    // Headlights & taillights
    final headlightPaint = Paint()..color = const Color(0xFFE2E8F0);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(28, 15), width: 14, height: 7),
      headlightPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(72, 15), width: 14, height: 7),
      headlightPaint,
    );

    final taillightPaint = Paint()..color = CadColors.occupied;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(22, 163, 16, 4.5),
        const Radius.circular(2),
      ),
      taillightPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(62, 163, 16, 4.5),
        const Radius.circular(2),
      ),
      taillightPaint,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TopDownCarPainter oldDelegate) =>
      oldDelegate.isReserved != isReserved;
}

/// Architectural parking bay stall widget reproducing the CAD floorplan styling.
class CadBayTile extends StatelessWidget {
  final ParkingSlotModel slot;
  final BayOrientation orientation;
  final bool isSelected;
  final bool isDimmed;
  final VoidCallback? onTap;

  const CadBayTile({
    super.key,
    required this.slot,
    required this.orientation,
    required this.isSelected,
    this.isDimmed = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bool isVacant = slot.isAvailable;
    final bool isOccupied = slot.isOccupied;
    final bool isReserved = slot.isReserved;
    final bool isMaintenance = slot.isMaintenance;
    final bool hasCar = isOccupied || isReserved;

    final Color statusColor = isVacant
        ? CadColors.vacant
        : (isOccupied
            ? CadColors.occupied
            : (isReserved ? CadColors.reserved : CadColors.maintenance));
    final String statusText = isVacant
        ? 'VACANT'
        : (isOccupied
            ? 'OCCUPIED'
            : (isReserved ? 'RESERVED' : 'MAINT'));

    final isHorizontal = orientation == BayOrientation.east ||
        orientation == BayOrientation.west;

    final Widget headerChip = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: statusColor,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: statusColor.withAlpha(190),
                blurRadius: 6,
              ),
            ],
          ),
        ),
        const SizedBox(width: 4),
        Text(
          slot.slotId,
          style: const TextStyle(
            fontFamily: 'monospace',
            fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.4,
            color: CadColors.textStrong,
          ),
        ),
        if (slot.type == SlotType.evCharging) ...[
          const SizedBox(width: 3),
          const Icon(
            Icons.bolt_rounded,
            size: 13,
            color: CadColors.cyan,
          ),
        ] else if (slot.type == SlotType.disabled) ...[
          const SizedBox(width: 3),
          const Icon(
            Icons.accessible_rounded,
            size: 13,
            color: CadColors.adaBlue,
          ),
        ],
      ],
    );

    final Widget statusBadge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: statusColor.withAlpha(38),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(
          color: statusColor.withAlpha(155),
          width: 1,
        ),
      ),
      child: Text(
        statusText,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
          color: isVacant
              ? CadColors.vacant
              : (isOccupied
                  ? const Color(0xFFFCA5A5)
                  : (isReserved
                      ? const Color(0xFFFCD34D)
                      : const Color(0xFFCBD5E1))),
        ),
      ),
    );

    final Widget bayBody = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: isSelected
            ? CadColors.accentBlue.withAlpha(48)
            : CadColors.bayBg.withAlpha(228),
        border: _resolveBayBorder(),
        boxShadow: isSelected
            ? [
                BoxShadow(
                  color: CadColors.accentBlue.withAlpha(110),
                  blurRadius: 12,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      child: Stack(
        children: [
          if (isSelected)
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: CadColors.cyan.withAlpha(185),
                      width: 1.2,
                    ),
                  ),
                ),
              ),
            ),
          if (hasCar)
            Positioned.fill(
              child: CustomPaint(
                painter: _OccupiedHatchPainter(
                  color: isReserved
                      ? CadColors.reserved.withAlpha(32)
                      : CadColors.occupied.withAlpha(26),
                ),
              ),
            ),
          if (isReserved)
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.all(3.5),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: CadColors.reserved.withAlpha(115),
                      width: 1,
                    ),
                  ),
                ),
              ),
            ),
          if (hasCar)
            Positioned.fill(
              child: Center(
                child: CadTopDownCar(
                  status: slot.status,
                  orientation: orientation,
                ),
              ),
            )
          else if (isMaintenance) ...[
            Positioned.fill(
              child: DiagonalHatchOverlay(
                color: CadColors.maintenance.withAlpha(64),
                step: 8.5,
                strokeWidth: 1.1,
              ),
            ),
            Positioned.fill(
              child: Center(
                child: Icon(
                  Icons.build_rounded,
                  size: 20,
                  color: CadColors.maintenance.withAlpha(225),
                ),
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
            child: isHorizontal
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: orientation == BayOrientation.east
                        ? [
                            Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [headerChip, statusBadge],
                            ),
                            const SizedBox.shrink(),
                          ]
                        : [
                            const SizedBox.shrink(),
                            Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [headerChip, statusBadge],
                            ),
                          ],
                  )
                : Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: orientation == BayOrientation.north
                        ? [statusBadge, headerChip]
                        : [headerChip, statusBadge],
                  ),
          ),
        ],
      ),
    );

    Widget interactive = AnimatedScale(
      scale: isSelected ? 1.032 : 1.0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: isVacant
              ? () {
                  HapticFeedback.selectionClick();
                  onTap?.call();
                }
              : null,
          splashColor: CadColors.accentBlue.withAlpha(52),
          highlightColor: CadColors.accentBlue.withAlpha(26),
          child: bayBody,
        ),
      ),
    );

    if (isDimmed) {
      interactive = IgnorePointer(
        ignoring: true,
        child: Opacity(opacity: 0.22, child: interactive),
      );
    }

    return interactive;
  }

  Border _resolveBayBorder() {
    if (isSelected) {
      return Border.all(color: CadColors.accentBlue, width: 2.2);
    }

    final sideWall = BorderSide(
      color: CadColors.textStrong.withAlpha(125),
      width: 1.2,
    );
    final backWall = BorderSide(
      color: orientation == BayOrientation.east
          ? CadColors.cyan.withAlpha(190)
          : CadColors.textStrong.withAlpha(185),
      width: 2.0,
    );
    final openEdge = BorderSide(
      color: CadColors.borderBright.withAlpha(120),
      width: 0.8,
    );

    return switch (orientation) {
      BayOrientation.south => Border(
          top: backWall,
          left: sideWall,
          right: sideWall,
          bottom: openEdge,
        ),
      BayOrientation.north => Border(
          bottom: backWall,
          left: sideWall,
          right: sideWall,
          top: openEdge,
        ),
      BayOrientation.east => Border(
          left: backWall,
          top: sideWall,
          bottom: sideWall,
          right: openEdge,
        ),
      BayOrientation.west => Border(
          right: backWall,
          top: sideWall,
          bottom: sideWall,
          left: openEdge,
        ),
    };
  }
}

/// Complete fixed-proportion (`860 × 698`) LOT-01 Architectural CAD Floorplan canvas
/// matching `iot_simulator/index.html`.
class CadFloorplanCanvas extends StatelessWidget {
  static const double canvasWidth = 860.0;
  static const double canvasHeight = 698.0;

  final List<ParkingSlotModel> slots;
  final String? selectedSlotId;
  final SlotType? activeTypeFilter;
  final ValueChanged<ParkingSlotModel> onSelectSlot;

  const CadFloorplanCanvas({
    super.key,
    required this.slots,
    required this.onSelectSlot,
    this.selectedSlotId,
    this.activeTypeFilter,
  });

  @override
  Widget build(BuildContext context) {
    final zones = CadZoneLayout.fromSlots(slots);

    return SizedBox(
      width: canvasWidth,
      height: canvasHeight,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: CadColors.panelInset.withAlpha(220),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: CadColors.borderBright, width: 1.5),
          boxShadow: const [
            BoxShadow(
              color: Colors.black54,
              blurRadius: 18,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          children: [
            // Blueprint scale ruler header
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 4, 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'SEC-A // PERIMETER + CENTRAL ISLAND LOOP',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10,
                      letterSpacing: 0.9,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '0.0m ————— 30.0m ————— 60.0m',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10,
                      letterSpacing: 0.8,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  Text(
                    'N ↑',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10,
                      letterSpacing: 0.9,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),

            // Main outer asphalt facility enclosure
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: CadColors.asphalt,
                  border: Border.all(
                    color: const Color(0xFF94A3B8).withAlpha(140),
                    width: 2,
                  ),
                ),
                child: Column(
                  children: [
                    // 1. TOP PERIMETER ROW (North: GATE IN | A01..A06 | CONTROL)
                    SizedBox(
                      height: 118,
                      child: Row(
                        children: [
                          const _CornerBlock(
                            width: 112,
                            topLabel: 'GATE IN',
                            bottomLabel: 'SEC-NW',
                            isGatePortal: true,
                          ),
                          Expanded(
                            child: Row(
                              children: [
                                for (var i = 0; i < 6; i++)
                                  Expanded(
                                    child: i < zones.top.length
                                        ? _buildBay(
                                            zones.top[i],
                                            BayOrientation.south,
                                          )
                                        : const _BufferCell(label: 'CURB'),
                                  ),
                              ],
                            ),
                          ),
                          const _CornerBlock(
                            width: 132,
                            topLabel: 'CONTROL',
                            bottomLabel: 'NE-01',
                          ),
                        ],
                      ),
                    ),

                    // 2. UPPER DRIVING LANE (-> ENTRY)
                    const _HorizontalDrivingLane(
                      gateLabel: '→ ENTRY',
                      arrowGlyph: '→',
                      accentColor: CadColors.vacant,
                    ),

                    // 3. MIDDLE BAND (West ADA | West Lane | EV Dual Island | East Lane | East Bays)
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Left Perimeter Column (West ADA: A11, A12)
                          SizedBox(
                            width: 112,
                            child: Container(
                              color: CadColors.zoneSurface,
                              padding: const EdgeInsets.fromLTRB(6, 10, 0, 10),
                              child: Column(
                                children: [
                                  for (var i = 0; i < 2; i++) ...[
                                    if (i > 0) const SizedBox(height: 10),
                                    Expanded(
                                      child: i < zones.leftAda.length
                                          ? _buildBay(
                                              zones.leftAda[i],
                                              BayOrientation.east,
                                            )
                                          : const _BufferCell(
                                              label: 'ADA AISLE',
                                            ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),

                          // West Vertical Driving Lane (Upward arrows)
                          const _VerticalDrivingLane(arrowGlyph: '↑'),

                          // Center Dual Island (EV Charging: B01..B03 / Spine / B04..B06)
                          Expanded(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 12),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: const Color(0xFF131923),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color:
                                        const Color(0xFF94A3B8).withAlpha(122),
                                    width: 1.5,
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Expanded(
                                      child: Row(
                                        children: [
                                          for (var i = 0; i < 3; i++)
                                            Expanded(
                                              child:
                                                  i < zones.islandNorth.length
                                                      ? _buildBay(
                                                          zones.islandNorth[i],
                                                          BayOrientation.north,
                                                        )
                                                      : const _BufferCell(
                                                          label: 'ISLAND',
                                                        ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const _EvChargingConduitSpine(),
                                    Expanded(
                                      child: Row(
                                        children: [
                                          for (var i = 0; i < 3; i++)
                                            Expanded(
                                              child:
                                                  i < zones.islandSouth.length
                                                      ? _buildBay(
                                                          zones.islandSouth[i],
                                                          BayOrientation.south,
                                                        )
                                                      : const _BufferCell(
                                                          label: 'ISLAND',
                                                        ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),

                          // East Vertical Driving Lane (Downward arrows)
                          const _VerticalDrivingLane(arrowGlyph: '↓'),

                          // Right Perimeter Column (East: A07..A10)
                          SizedBox(
                            width: 132,
                            child: Container(
                              color: CadColors.zoneSurface,
                              child: Column(
                                children: [
                                  for (var i = 0; i < 4; i++)
                                    Expanded(
                                      child: i < zones.rightCol.length
                                          ? _buildBay(
                                              zones.rightCol[i],
                                              BayOrientation.west,
                                            )
                                          : const _BufferCell(label: 'WALL'),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // 4. LOWER DRIVING LANE (<- EXIT)
                    const _HorizontalDrivingLane(
                      gateLabel: '← EXIT',
                      arrowGlyph: '←',
                      accentColor: CadColors.reserved,
                    ),

                    // 5. BOTTOM PERIMETER ROW (South: GATE OUT | B07..B12 | UTILITY)
                    SizedBox(
                      height: 118,
                      child: Row(
                        children: [
                          const _CornerBlock(
                            width: 112,
                            topLabel: 'GATE OUT',
                            bottomLabel: 'SEC-SW',
                            isGatePortal: true,
                          ),
                          Expanded(
                            child: Row(
                              children: [
                                for (var i = 0; i < 6; i++)
                                  Expanded(
                                    child: i < zones.bottom.length
                                        ? _buildBay(
                                            zones.bottom[i],
                                            BayOrientation.north,
                                          )
                                        : const _BufferCell(label: 'CURB'),
                                  ),
                              ],
                            ),
                          ),
                          const _CornerBlock(
                            width: 132,
                            topLabel: 'UTILITY',
                            bottomLabel: 'SE-02',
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

  Widget _buildBay(ParkingSlotModel slot, BayOrientation orientation) {
    final isDimmed =
        activeTypeFilter != null && slot.type != activeTypeFilter;
    return CadBayTile(
      slot: slot,
      orientation: orientation,
      isSelected: slot.slotId == selectedSlotId && slot.isAvailable,
      isDimmed: isDimmed,
      onTap: () => onSelectSlot(slot),
    );
  }
}

class _CornerBlock extends StatelessWidget {
  final double width;
  final String topLabel;
  final String bottomLabel;
  final bool isGatePortal;

  const _CornerBlock({
    required this.width,
    required this.topLabel,
    required this.bottomLabel,
    this.isGatePortal = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: isGatePortal ? const Color(0xE60F172A) : CadColors.zoneSurface,
        border: Border.symmetric(
          vertical: BorderSide(
            color: isGatePortal
                ? CadColors.cyan.withAlpha(70)
                : const Color(0xFF94A3B8).withAlpha(65),
          ),
        ),
      ),
      child: CustomPaint(
        painter: isGatePortal ? null : const _HatchPatternPainter(),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              topLabel,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
                color: isGatePortal
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              bottomLabel,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 9.5,
                letterSpacing: 0.9,
                color: Color(0xFF64748B),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BufferCell extends StatelessWidget {
  final String label;

  const _BufferCell({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: CadColors.zoneSurface,
        border: Border.all(color: const Color(0xFF94A3B8).withAlpha(40)),
      ),
      child: CustomPaint(
        painter: const _HatchPatternPainter(),
        child: Center(
          child: Text(
            label,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 9,
              letterSpacing: 0.9,
              color: Color(0xFF475569),
            ),
          ),
        ),
      ),
    );
  }
}

class _HatchPatternPainter extends CustomPainter {
  const _HatchPatternPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF94A3B8).withAlpha(18)
      ..strokeWidth = 2.0;

    const step = 12.0;
    for (double d = -size.height; d < size.width + size.height; d += step) {
      canvas.drawLine(
        Offset(d, size.height),
        Offset(d + size.height, 0),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HatchPatternPainter oldDelegate) => false;
}

class _OccupiedHatchPainter extends CustomPainter {
  final Color color;

  const _OccupiedHatchPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2;

    const step = 9.0;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (double d = -size.height; d < size.width + size.height; d += step) {
      canvas.drawLine(
        Offset(d, size.height),
        Offset(d + size.height, 0),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OccupiedHatchPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _HorizontalDrivingLane extends StatelessWidget {
  final String gateLabel;
  final String arrowGlyph;
  final Color accentColor;

  const _HorizontalDrivingLane({
    required this.gateLabel,
    required this.arrowGlyph,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 54,
      decoration: BoxDecoration(
        color: CadColors.asphalt,
        border: Border.symmetric(
          horizontal: BorderSide(color: Colors.white.withAlpha(36)),
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            left: 112,
            right: 132,
            child: CustomPaint(
              size: const Size(double.infinity, 3),
              painter: const _DashedRoadLinePainter(axis: Axis.horizontal),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xC70F141D),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: accentColor.withAlpha(150)),
                  ),
                  child: Text(
                    gateLabel,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.6,
                      color: accentColor == CadColors.vacant
                          ? const Color(0xFF86EFAC)
                          : const Color(0xFFFDE68A),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < 4; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 22),
                        child: Text(
                          arrowGlyph,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: CadColors.textStrong.withAlpha(170),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 64),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VerticalDrivingLane extends StatelessWidget {
  final String arrowGlyph;

  const _VerticalDrivingLane({required this.arrowGlyph});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 56,
      child: Container(
        color: CadColors.asphalt,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              top: 10,
              bottom: 10,
              child: CustomPaint(
                size: const Size(3, double.infinity),
                painter: const _DashedRoadLinePainter(axis: Axis.vertical),
              ),
            ),
            Column(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                for (var i = 0; i < 2; i++)
                  Container(
                    color: CadColors.asphalt,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 3,
                    ),
                    child: Text(
                      arrowGlyph,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: CadColors.textStrong.withAlpha(165),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedRoadLinePainter extends CustomPainter {
  final Axis axis;

  const _DashedRoadLinePainter({required this.axis});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = CadColors.laneYellow.withAlpha(220)
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.butt;

    const dash = 18.0;
    const gap = 14.0;

    if (axis == Axis.horizontal) {
      final y = size.height / 2;
      for (double x = 0; x < size.width; x += dash + gap) {
        final end = (x + dash).clamp(0.0, size.width);
        canvas.drawLine(Offset(x, y), Offset(end, y), paint);
      }
    } else {
      final x = size.width / 2;
      for (double y = 0; y < size.height; y += dash + gap) {
        final end = (y + dash).clamp(0.0, size.height);
        canvas.drawLine(Offset(x, y), Offset(x, end), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRoadLinePainter oldDelegate) =>
      oldDelegate.axis != axis;
}

class _EvChargingConduitSpine extends StatelessWidget {
  const _EvChargingConduitSpine();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xF20F172A),
            Color(0xF2162234),
            Color(0xF20F172A),
          ],
        ),
        border: Border.symmetric(
          horizontal: BorderSide(color: CadColors.cyan.withAlpha(90)),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _cyanDot(),
          const SizedBox(width: 6),
          const Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'EV CHARGING CONDUIT • 22KW SMART LOAD BALANCING • DUAL ISLAND',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.0,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                  color: CadColors.cyan,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          _cyanDot(),
        ],
      ),
    );
  }

  Widget _cyanDot() {
    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(
        color: CadColors.cyan,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: CadColors.cyan.withAlpha(190),
            blurRadius: 6,
          ),
        ],
      ),
    );
  }
}

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'app_theme.dart';

/// Generates and caches custom map markers displaying live available slot counts.
class MapMarkerGenerator {
  MapMarkerGenerator._();

  static final Map<String, BitmapDescriptor> _cache =
      <String, BitmapDescriptor>{};

  /// Builds a distinct blue current-location dot marker with a soft outer halo.
  static Future<BitmapDescriptor> createCurrentLocationMarker() async {
    const cacheKey = 'current_user_location_dot';
    final cached = _cache[cacheKey];
    if (cached != null) {
      return cached;
    }

    try {
      const size = 72.0;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      const center = Offset(size / 2, size / 2);

      canvas.drawCircle(
        center,
        30,
        Paint()..color = const Color(0xFF1976D2).withAlpha(55),
      );
      canvas.drawCircle(
        center,
        17,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        center,
        13,
        Paint()..color = const Color(0xFF1565C0),
      );

      final picture = recorder.endRecording();
      final image = await picture.toImage(size.toInt(), size.toInt());
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final descriptor = BitmapDescriptor.bytes(
        byteData!.buffer.asUint8List(),
        width: 36,
      );
      _cache[cacheKey] = descriptor;
      return descriptor;
    } catch (_) {
      return BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure);
    }
  }

  /// Builds a custom pill-pin [BitmapDescriptor] showing [availableSlots].
  static Future<BitmapDescriptor> createAvailabilityMarker({
    required int availableSlots,
    required bool isSelected,
  }) async {
    final cacheKey = 'slots_${availableSlots}_selected_$isSelected';
    final cached = _cache[cacheKey];
    if (cached != null) {
      return cached;
    }

    try {
      final bytes = await _drawMarkerPng(
        availableSlots: availableSlots,
        isSelected: isSelected,
      );
      final descriptor = BitmapDescriptor.bytes(
        bytes,
        width: isSelected ? 96 : 86,
      );
      _cache[cacheKey] = descriptor;
      return descriptor;
    } catch (_) {
      final fallbackHue = availableSlots > 0
          ? BitmapDescriptor.hueGreen
          : BitmapDescriptor.hueRed;
      return BitmapDescriptor.defaultMarkerWithHue(fallbackHue);
    }
  }

  static Future<Uint8List> _drawMarkerPng({
    required int availableSlots,
    required bool isSelected,
  }) async {
    const canvasWidth = 192.0;
    const canvasHeight = 108.0;
    const pillHeight = 72.0;
    const pointerHeight = 20.0;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    final Color fillColor;
    if (availableSlots <= 0) {
      fillColor = AppTheme.occupiedColor;
    } else if (isSelected) {
      fillColor = AppTheme.seedColor;
    } else {
      fillColor = AppTheme.availableColor;
    }

    final shadowPaint = Paint()
      ..color = Colors.black.withAlpha(55)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);

    final pillRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(10, 8, canvasWidth - 20, pillHeight),
      const Radius.circular(36),
    );

    canvas.drawRRect(pillRect.shift(const Offset(0, 4)), shadowPaint);

    final fillPaint = Paint()..color = fillColor;
    canvas.drawRRect(pillRect, fillPaint);

    final pointerPath = Path()
      ..moveTo(canvasWidth / 2 - 16, pillHeight + 6)
      ..lineTo(canvasWidth / 2, pillHeight + pointerHeight + 6)
      ..lineTo(canvasWidth / 2 + 16, pillHeight + 6)
      ..close();
    canvas.drawPath(pointerPath, fillPaint);

    final borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = isSelected ? 5.0 : 3.5;
    canvas.drawRRect(pillRect, borderPaint);

    // Draw "P" circular badge on the left side of the marker pill.
    final badgeCenter = const Offset(44, 8 + pillHeight / 2);
    canvas.drawCircle(
      badgeCenter,
      21,
      Paint()..color = Colors.white.withAlpha(45),
    );

    final pTextPainter = TextPainter(
      text: const TextSpan(
        text: 'P',
        style: TextStyle(
          color: Colors.white,
          fontSize: 26,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    pTextPainter.paint(
      canvas,
      Offset(
        badgeCenter.dx - pTextPainter.width / 2,
        badgeCenter.dy - pTextPainter.height / 2,
      ),
    );

    final label = availableSlots > 0 ? '$availableSlots Free' : 'Full';
    final countPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 25,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: 112);

    countPainter.paint(
      canvas,
      Offset(
        74 + (96 - countPainter.width) / 2,
        8 + (pillHeight - countPainter.height) / 2,
      ),
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(
      canvasWidth.toInt(),
      canvasHeight.toInt(),
    );
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }
}

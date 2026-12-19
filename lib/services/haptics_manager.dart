import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Central controller for all haptic feedback triggers across iOS, Android, and desktop.
/// Uses reliable physical vibration primitives (lightImpact, mediumImpact, heavyImpact)
/// which are supported across modern Android OS releases.
class HapticsManager {
  static final HapticsManager _instance = HapticsManager._internal();
  factory HapticsManager() => _instance;
  HapticsManager._internal();

  bool isHapticsEnabled = true;
  DateTime _lastDragTick = DateTime.fromMillisecondsSinceEpoch(0);

  /// Micro-tick fired on button tap, micro-nudge, or fine adjustment.
  Future<void> tickNudge() async {
    if (!isHapticsEnabled) return;
    try {
      await HapticFeedback.lightImpact();
    } catch (e) {
      debugPrint('Haptic error: $e');
    }
  }

  /// Tactile tick during finger dragging across the canvas.
  /// Throttled to ~50ms so dragging feels physically textured and responsive.
  Future<void> dragTick() async {
    if (!isHapticsEnabled) return;
    final now = DateTime.now();
    if (now.difference(_lastDragTick).inMilliseconds < 50) return;
    _lastDragTick = now;
    try {
      await HapticFeedback.lightImpact();
    } catch (_) {}
  }

  /// Grid snap tick fired when an item aligns with a grid division or laser guide.
  Future<void> gridSnapTick() async {
    if (!isHapticsEnabled) return;
    try {
      await HapticFeedback.mediumImpact();
    } catch (e) {
      debugPrint('Haptic error: $e');
    }
  }

  /// Fired when an individual item reaches ≤ 0.100% precision.
  Future<void> itemPerfectionSnap() async {
    if (!isHapticsEnabled) return;
    try {
      await HapticFeedback.mediumImpact();
      await Future.delayed(const Duration(milliseconds: 70));
      await HapticFeedback.lightImpact();
    } catch (e) {
      debugPrint('Haptic error: $e');
    }
  }

  /// Fired when the whole level is validated with ≤ 0.100% total deviation.
  Future<void> levelMasteredRhythm() async {
    if (!isHapticsEnabled) return;
    try {
      await HapticFeedback.heavyImpact();
      await Future.delayed(const Duration(milliseconds: 100));
      await HapticFeedback.mediumImpact();
      await Future.delayed(const Duration(milliseconds: 120));
      await HapticFeedback.heavyImpact();
    } catch (e) {
      debugPrint('Haptic error: $e');
    }
  }

  /// Minor warning buzz when item moves away from alignment or fails validation.
  Future<void> deviationWarning() async {
    if (!isHapticsEnabled) return;
    try {
      await HapticFeedback.lightImpact();
      await Future.delayed(const Duration(milliseconds: 60));
      await HapticFeedback.lightImpact();
    } catch (e) {
      debugPrint('Haptic error: $e');
    }
  }

  /// Light haptic tick when item hovers over valid category slot
  Future<void> hoverSlotTick() async {
    if (!isHapticsEnabled) return;
    try {
      await HapticFeedback.lightImpact();
    } catch (e) {
      debugPrint('Haptic error: $e');
    }
  }

  /// Rejection wobble haptic when placement violates order
  Future<void> rejectionWobble() async {
    if (!isHapticsEnabled) return;
    try {
      await HapticFeedback.mediumImpact();
      await Future.delayed(const Duration(milliseconds: 80));
      await HapticFeedback.mediumImpact();
    } catch (e) {
      debugPrint('Haptic error: $e');
    }
  }

  /// Firm tactile click
  Future<void> firmAlignmentClick() async {
    if (!isHapticsEnabled) return;
    try {
      await HapticFeedback.heavyImpact();
    } catch (e) {
      debugPrint('Haptic error: $e');
    }
  }

  /// Rhythmic heartbeat thump under stress/anxiety
  Future<void> heartbeatThump() async {
    if (!isHapticsEnabled) return;
    try {
      await HapticFeedback.heavyImpact();
      await Future.delayed(const Duration(milliseconds: 100));
      await HapticFeedback.lightImpact();
    } catch (e) {
      debugPrint('Haptic error: $e');
    }
  }
}

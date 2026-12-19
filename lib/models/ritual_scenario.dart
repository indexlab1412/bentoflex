import 'package:flutter/material.dart';

enum RitualStepState {
  pending,
  inProgress,
  completed,
  needsRecheck,
}

class HomeCheckItem {
  final String id;
  final String title;
  final String description;
  final String emoji;
  final IconData icon;
  bool isChecked;
  int clickCount; // e.g. 3 clicks for door lock
  final int requiredClicks;

  HomeCheckItem({
    required this.id,
    required this.title,
    required this.description,
    required this.emoji,
    required this.icon,
    this.isChecked = false,
    this.clickCount = 0,
    this.requiredClicks = 1,
  });

  void reset() {
    isChecked = false;
    clickCount = 0;
  }
}

class ContaminationSpot {
  final Offset position;
  final double radius;
  double cleanPercentage; // 0.0 (dirty) to 1.0 (spotless)

  ContaminationSpot({
    required this.position,
    required this.radius,
    this.cleanPercentage = 0.0,
  });

  bool get isSpotless => cleanPercentage >= 0.999;
}

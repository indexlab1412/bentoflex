import 'package:flutter/material.dart';
import '../models/game_item.dart';
import '../services/haptics_manager.dart';
import '../services/audio_manager.dart';

enum NudgeStep {
  coarse(1.0, "Gentle 🌸"),
  fine(0.1, "Tiny 🐾"),
  micro(0.01, "Micro ✨");

  final double value;
  final String label;
  const NudgeStep(this.value, this.label);
}



class VernierConsole extends StatefulWidget {
  final List<PlacableItem> items;
  final int selectedIndex;
  final ValueChanged<int> onItemSelected;
  final void Function(Offset delta) onNudgePosition;
  final void Function(double deltaDegrees) onNudgeRotation;
  final VoidCallback onSnapZeroAngle;
  final VoidCallback onSnapRightAngle;
  final VoidCallback onSnapGrid;

  const VernierConsole({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onItemSelected,
    required this.onNudgePosition,
    required this.onNudgeRotation,
    required this.onSnapZeroAngle,
    required this.onSnapRightAngle,
    required this.onSnapGrid,
  });

  @override
  State<VernierConsole> createState() => _VernierConsoleState();
}

class _VernierConsoleState extends State<VernierConsole> {
  NudgeStep _selectedStep = NudgeStep.fine;
  final HapticsManager _haptics = HapticsManager();
  final AudioManager _audio = AudioManager();

  void _triggerNudge(Offset delta) {
    _haptics.tickNudge();
    _audio.playClick();
    widget.onNudgePosition(delta);
  }

  void _triggerRotation(double deltaDegrees) {
    _haptics.tickNudge();
    _audio.playClick();
    widget.onNudgeRotation(deltaDegrees);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty || widget.selectedIndex >= widget.items.length) {
      return const SizedBox.shrink();
    }

    final selectedItem = widget.items[widget.selectedIndex];
    final metrics = selectedItem.calculateDeviation();

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFFFF9F5), // Sweet marshmallow cream
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFFF70A6).withValues(alpha: 0.15),
            blurRadius: 20,
            offset: const Offset(0, -6),
          ),
        ],
        border: const Border(
          top: BorderSide(color: Color(0xFFFFCCD5), width: 1.5),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 1. Item Selector Tabs with cute icons
          _buildItemSelectorRow(),

          const SizedBox(height: 8),

          // 2. Actionable Directional Telemetry Readout
          _buildDirectionalGuidanceBanner(selectedItem, metrics),

          const SizedBox(height: 8),

          // 3. Step Resolution Selectors
          _buildResolutionControls(),

          const SizedBox(height: 8),

          // 4. Directional D-Pad & Rotation / Bubble Level Console
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Directional Nudge D-Pad
                _buildDirectionalPad(metrics),

                // Divider
                Container(
                  height: 125,
                  width: 1.5,
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  color: const Color(0xFFFFCCD5),
                ),

                // Angular Vernier & Spirit Level Console
                _buildAngularConsole(selectedItem, metrics),
              ],
            ),
          ),

          const SizedBox(height: 8),

          // 5. Quick Snap Shortcuts
          _buildQuickSnapRow(),
        ],
      ),
    );
  }

  Widget _buildItemSelectorRow() {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: widget.items.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final item = widget.items[index];
          final isSelected = index == widget.selectedIndex;
          final itemMetrics = item.calculateDeviation();
          final isPerfect = itemMetrics.isWithinTenthPercent;

          return InkWell(
            onTap: () {
              _haptics.tickNudge();
              widget.onItemSelected(index);
            },
            borderRadius: BorderRadius.circular(12),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: isSelected ? const Color(0xFFFF70A6) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isPerfect
                      ? const Color(0xFF06D6A0)
                      : (isSelected ? const Color(0xFFFF5D8F) : const Color(0xFFFFCCD5)),
                  width: isPerfect ? 2 : 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: isSelected
                        ? const Color(0xFFFF70A6).withValues(alpha: 0.3)
                        : Colors.black.withValues(alpha: 0.03),
                    blurRadius: 4,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(item.label, style: const TextStyle(fontSize: 14)),
                  const SizedBox(width: 6),
                  Text(
                    item.title,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                      color: isSelected ? Colors.white : const Color(0xFF4A343D),
                    ),
                  ),
                  const SizedBox(width: 4),
                  if (isPerfect)
                    const Icon(Icons.check_circle, size: 14, color: Color(0xFF06D6A0))
                  else if (!itemMetrics.isRotationPerfect)
                    const Icon(Icons.screen_rotation, size: 12, color: Color(0xFFFF9E79))
                  else
                    const Icon(Icons.near_me, size: 12, color: Color(0xFFFF5D8F)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDirectionalGuidanceBanner(PlacableItem item, ItemDeviationMetrics metrics) {
    final isWithinTarget = metrics.isWithinTenthPercent;
    final statusColor = isWithinTarget ? const Color(0xFF06D6A0) : const Color(0xFFFF5D8F);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: statusColor.withValues(alpha: 0.5), width: 1.2),
      ),
      child: Row(
        children: [
          Icon(
            isWithinTarget ? Icons.favorite : Icons.favorite_border,
            size: 15,
            color: statusColor,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              metrics.aestheticVisualHint,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: isWithinTarget ? const Color(0xFF06D6A0) : const Color(0xFF2E2028),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              isWithinTarget
                  ? "SWEET ✨"
                  : (metrics.euclideanDistance < 15 ? "Almost! 🌸" : "Aligning 💖"),
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: statusColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResolutionControls() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          const Text(
            "NUDGE STEP:",
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
              color: Color(0xFF8A6B75),
            ),
          ),
          const SizedBox(width: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: NudgeStep.values.map((step) {
              final isSel = _selectedStep == step;
              return InkWell(
                onTap: () {
                  _haptics.tickNudge();
                  setState(() => _selectedStep = step);
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: isSel ? const Color(0xFFFF70A6) : Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isSel ? const Color(0xFFFF5D8F) : const Color(0xFFFFCCD5),
                      width: 1.2,
                    ),
                    boxShadow: [
                      if (isSel)
                        BoxShadow(
                          color: const Color(0xFFFF70A6).withValues(alpha: 0.3),
                          blurRadius: 4,
                        ),
                    ],
                  ),
                  child: Text(
                    step.label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: isSel ? FontWeight.bold : FontWeight.w600,
                      color: isSel ? Colors.white : const Color(0xFF4A343D),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildDirectionalPad(ItemDeviationMetrics metrics) {
    final stepVal = _selectedStep.value;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          "PRECISION D-PAD",
          style: TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.8,
            color: Color(0xFF8A6B75),
          ),
        ),
        const SizedBox(height: 4),
        _dpadButton(
          Icons.keyboard_arrow_up,
          () => _triggerNudge(Offset(0, -stepVal)),
          highlight: metrics.vectorToTarget.dy < -0.4,
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _dpadButton(
              Icons.keyboard_arrow_left,
              () => _triggerNudge(Offset(-stepVal, 0)),
              highlight: metrics.vectorToTarget.dx < -0.4,
            ),
            Container(
              width: 34,
              height: 34,
              margin: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(
                  color: metrics.isPositionPerfect ? const Color(0xFF06D6A0) : const Color(0xFFFF70A6),
                  width: 2.0,
                ),
              ),
              child: Icon(
                metrics.isPositionPerfect ? Icons.favorite : Icons.gps_fixed,
                size: 15,
                color: metrics.isPositionPerfect ? const Color(0xFF06D6A0) : const Color(0xFFFF70A6),
              ),
            ),
            _dpadButton(
              Icons.keyboard_arrow_right,
              () => _triggerNudge(Offset(stepVal, 0)),
              highlight: metrics.vectorToTarget.dx > 0.4,
            ),
          ],
        ),
        _dpadButton(
          Icons.keyboard_arrow_down,
          () => _triggerNudge(Offset(0, stepVal)),
          highlight: metrics.vectorToTarget.dy > 0.4,
        ),
      ],
    );
  }

  Widget _dpadButton(IconData icon, VoidCallback onPressed, {bool highlight = false}) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 40,
        height: 34,
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: highlight ? const Color(0xFFFFE6EC) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: highlight ? const Color(0xFFFF5D8F) : const Color(0xFFFFCCD5),
            width: highlight ? 1.8 : 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Icon(
          icon,
          color: highlight ? const Color(0xFFFF0055) : const Color(0xFF4A343D),
          size: 22,
        ),
      ),
    );
  }

  double _jogWheelDragAccumulator = 0.0;

  Widget _buildAngularConsole(PlacableItem item, ItemDeviationMetrics metrics) {
    final isLevel = metrics.isRotationPerfect;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              "TILT: ",
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.8,
                color: Color(0xFF8A6B75),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: isLevel ? const Color(0xFFE8FAF5) : const Color(0xFFFFF0F4),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                isLevel ? "0.00° LEVEL ✓" : "${item.rotationDegrees.toStringAsFixed(2)}°",
                style: TextStyle(
                  fontSize: 10,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.bold,
                  color: isLevel ? const Color(0xFF06D6A0) : const Color(0xFFFF0055),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),

        // Pastel Bubble Vial
        _buildBubbleLevelVial(item.rotationDegrees),

        const SizedBox(height: 6),

        // ANALOG ROTARY JOG WHEEL
        _buildRotaryJogWheel(item),

        const SizedBox(height: 6),

        // Step Buttons: 2x2 grid for compact elegance
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _rotButton("⟲ -0.1°", () => _triggerRotation(-0.1)),
                const SizedBox(width: 4),
                _rotButton("+0.1° ⟳", () => _triggerRotation(0.1)),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _rotButton("⟲ -0.01°", () => _triggerRotation(-0.01)),
                const SizedBox(width: 4),
                _rotButton("+0.01° ⟳", () => _triggerRotation(0.01)),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRotaryJogWheel(PlacableItem item) {
    return GestureDetector(
      onHorizontalDragUpdate: (details) {
        _jogWheelDragAccumulator += details.delta.dx;
        // 3px drag = 0.1 degree adjustment
        if (_jogWheelDragAccumulator.abs() >= 3.0) {
          final steps = (_jogWheelDragAccumulator / 3.0).truncate();
          final deltaDeg = steps * 0.1;
          _jogWheelDragAccumulator -= steps * 3.0;
          _triggerRotation(deltaDeg);
        }
      },
      child: Container(
        width: 148,
        height: 24,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFFFCCD5), width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: CustomPaint(
            painter: _JogWheelPainter(angleDegrees: item.rotationDegrees),
            child: const Center(
              child: Text(
                "⟵ ROTATE DIAL ⟶",
                style: TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.8,
                  color: Color(0xFF8A6B75),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBubbleLevelVial(double degrees) {
    double normalizedDeg = degrees;
    if (normalizedDeg > 180) normalizedDeg -= 360;
    final bubbleOffset = (normalizedDeg / 20.0).clamp(-1.0, 1.0);
    final isCentered = normalizedDeg.abs() <= 0.36;

    return Container(
      width: 120,
      height: 22,
      decoration: BoxDecoration(
        color: const Color(0xFFFFF0F4),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: isCentered ? const Color(0xFF06D6A0) : const Color(0xFFFF85A1),
          width: 1.8,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(width: 1.5, height: 16, color: const Color(0xFFFF85A1).withValues(alpha: 0.5)),
              const SizedBox(width: 16),
              Container(width: 1.5, height: 16, color: const Color(0xFFFF85A1).withValues(alpha: 0.5)),
            ],
          ),
          Align(
            alignment: Alignment(bubbleOffset, 0),
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isCentered ? const Color(0xFF06D6A0) : const Color(0xFFFF5D8F),
                boxShadow: [
                  BoxShadow(
                    color: (isCentered ? const Color(0xFF06D6A0) : const Color(0xFFFF5D8F)).withValues(alpha: 0.5),
                    blurRadius: 4,
                  ),
                ],
              ),
              child: const Center(
                child: Text("🍓", style: TextStyle(fontSize: 8)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _rotButton(String label, VoidCallback onPressed) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFFFCCD5), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 2,
            ),
          ],
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontFamily: 'monospace',
            fontWeight: FontWeight.bold,
            color: Color(0xFF4A343D),
          ),
        ),
      ),
    );
  }

  Widget _buildQuickSnapRow() {
    return Row(
      children: [
        Expanded(
          child: _quickActionChip("Snap 90°", Icons.crop_rotate, () {
            _haptics.gridSnapTick();
            _audio.playClick();
            widget.onSnapRightAngle();
          }),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _quickActionChip("Snap Grid (10px)", Icons.grid_4x4, () {
            _haptics.gridSnapTick();
            _audio.playClick();
            widget.onSnapGrid();
          }),
        ),
      ],
    );
  }

  Widget _quickActionChip(String label, IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFFFCCD5), width: 1.2),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: const Color(0xFFFF70A6)),
              const SizedBox(width: 4),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF4A343D),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _JogWheelPainter extends CustomPainter {
  final double angleDegrees;

  _JogWheelPainter({required this.angleDegrees});

  @override
  void paint(Canvas canvas, Size size) {
    final tickPaint = Paint()
      ..color = const Color(0xFFFF85A1).withValues(alpha: 0.5)
      ..strokeWidth = 1.2;

    final centerPaint = Paint()
      ..color = const Color(0xFFFF0055)
      ..strokeWidth = 2.0;

    // Moving tick lines based on rotation angle
    const tickSpacing = 8.0;
    final offset = (angleDegrees * 4.0) % tickSpacing;

    for (double x = -tickSpacing + offset; x < size.width + tickSpacing; x += tickSpacing) {
      canvas.drawLine(Offset(x, 2), Offset(x, size.height - 2), tickPaint);
    }

    // Center alignment needle
    canvas.drawLine(
      Offset(size.width / 2, 0),
      Offset(size.width / 2, size.height),
      centerPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _JogWheelPainter oldDelegate) {
    return oldDelegate.angleDegrees != angleDegrees;
  }
}


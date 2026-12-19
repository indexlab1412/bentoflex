import 'package:flutter/material.dart';
import '../models/level_config.dart';
import '../services/haptics_manager.dart';

class DeviationHud extends StatefulWidget {
  final LevelConfig level;
  final LevelDeviationResult result;
  final int selectedIndex;
  final ValueChanged<int> onSelectIndex;
  final bool showGhostGuides;
  final bool showLaserLevel;
  final bool showMagnifier;
  final bool showAssistCues; // Hardcore mode toggle!
  final bool pawsAssistActive;
  final int remainingSeals;
  final VoidCallback onToggleGhosts;
  final VoidCallback onToggleLaser;
  final VoidCallback onToggleMagnifier;
  final VoidCallback onToggleAssistCues;
  final VoidCallback? onTogglePawsAssist;
  final VoidCallback onValidateAndSeal;

  const DeviationHud({
    super.key,
    required this.level,
    required this.result,
    required this.selectedIndex,
    required this.onSelectIndex,
    required this.showGhostGuides,
    required this.showLaserLevel,
    required this.showMagnifier,
    required this.showAssistCues,
    this.pawsAssistActive = false,
    this.remainingSeals = 3,
    required this.onToggleGhosts,
    required this.onToggleLaser,
    required this.onToggleMagnifier,
    required this.onToggleAssistCues,
    this.onTogglePawsAssist,
    required this.onValidateAndSeal,
  });

  @override
  State<DeviationHud> createState() => _DeviationHudState();
}

class _DeviationHudState extends State<DeviationHud> {
  bool _isInspectorExpanded = false;
  bool _hasInspectedCurrent = false;
  int _failedValidationCount = 0;
  LevelDeviationResult? _lastInspectedResult;

  @override
  void didUpdateWidget(covariant DeviationHud oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.result != oldWidget.result && !widget.showAssistCues) {
      // Piece moved or rotated in hardcore mode: reset validation until player validates again
      _hasInspectedCurrent = false;
    }
  }

  void _runHardcoreValidation() {
    setState(() {
      _hasInspectedCurrent = true;
      _lastInspectedResult = widget.result;
    });

    if (widget.result.passedStrictStandard) {
      widget.onValidateAndSeal();
    } else {
      _failedValidationCount++;
      HapticsManager().deviationWarning();
      _showHardcoreInspectionModal();
    }
  }

  void _showHardcoreInspectionModal() {
    final reportResult = _lastInspectedResult ?? widget.result;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFFF9F5),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFE6EC),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.search, color: Color(0xFFFF5D8F), size: 22),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "PRO INSPECTION ✨",
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF2E2028),
                          ),
                        ),
                        Text(
                          "Visual Harmony & Fit Assessment",
                          style: TextStyle(fontSize: 11, color: Color(0xFF8A6B75)),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF5D8F).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          reportResult.harmonyHearts,
                          style: const TextStyle(fontSize: 11),
                        ),
                        Text(
                          reportResult.harmonyStatusText,
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFFF5D8F),
                            fontSize: 9.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                "Sweet Harmony requires all items to be in place. Here are gentle tips:",
                style: TextStyle(fontSize: 12, color: Color(0xFF5A444D)),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: widget.level.items.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final item = widget.level.items[index];
                    final m = item.calculateDeviation();
                    final pass = m.isWithinTenthPercent;

                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: pass ? const Color(0xFF06D6A0) : const Color(0xFFFFCCD5),
                          width: pass ? 1.5 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            pass ? Icons.check_circle : Icons.favorite_border,
                            color: pass ? const Color(0xFF06D6A0) : const Color(0xFFFF5D8F),
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "${item.label} ${item.title}",
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF2E2028)),
                                ),
                                Text(
                                  pass ? "✓ Perfect Harmony ✨" : m.primaryDiagnosticMessage,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    color: pass ? const Color(0xFF0F5132) : const Color(0xFFFF0055),
                                  ),
                                ),
                                if (!pass) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    m.simpleFriendlyCues,
                                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF8A6B75)),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                m.harmonyHearts,
                                style: const TextStyle(fontSize: 10),
                              ),
                              Text(
                                m.harmonyBadgeLabel,
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: pass ? const Color(0xFF06D6A0) : const Color(0xFFFF5D8F),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  if (widget.onTogglePawsAssist != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          widget.onTogglePawsAssist?.call();
                        },
                        icon: const Text("🐾", style: TextStyle(fontSize: 14)),
                        label: Text(
                          widget.pawsAssistActive ? "HINTS ACTIVE" : "PAWS ASSIST ✨",
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFFF0055),
                          side: const BorderSide(color: Color(0xFFFF5D8F), width: 1.5),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  if (widget.onTogglePawsAssist != null) const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFF70A6),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text("TWEAK & ADJUST 💖", style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isHardcore = !widget.showAssistCues;
    final isPassing = widget.result.passedStrictStandard;
    final maxDev = widget.result.maxDeviationPercent;
    final threshold = widget.result.toleranceThresholdPercent;

    // Candy Crush vibrant palette
    final primaryPink = const Color(0xFFFF5D8F);
    final mintSuccess = const Color(0xFF06D6A0);
    final statusColor = (!isHardcore || _hasInspectedCurrent)
        ? (isPassing ? mintSuccess : (maxDev < 1.0 ? const Color(0xFFFF9E79) : primaryPink))
        : const Color(0xFF8A6B75);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF9F5), // Soft marshmallow vanilla
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFFF70A6).withValues(alpha: 0.12),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border(
          bottom: BorderSide(
            color: (!isHardcore && isPassing) ? mintSuccess : const Color(0xFFFFB4C8),
            width: 2.0,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Row 1: Level Title + Cute Icon + Candy Deviation Meter
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Level Info with cute emoji badge
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFE6EC),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFFF85A1), width: 1.5),
                      ),
                      child: Center(
                        child: Text(
                          widget.level.iconEmoji,
                          style: const TextStyle(fontSize: 18),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  widget.level.title,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF2E2028),
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ),
                              if (isHardcore) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFF5D8F),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    "PRO ✨",
                                    style: TextStyle(
                                      fontSize: 8,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          Text(
                            widget.level.subtitle,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF8A6B75),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Harmony Score Pill (In Pro mode, hides live status until user checks!)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: (isHardcore && !_hasInspectedCurrent)
                      ? const Color(0xFFF3EAEF)
                      : (isPassing ? const Color(0xFFE8FAF5) : const Color(0xFFFFF0F4)),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: statusColor,
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: statusColor.withValues(alpha: 0.25),
                      blurRadius: 8,
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          (isHardcore && !_hasInspectedCurrent)
                              ? "♡ ♡ ♡ ♡ ♡"
                              : widget.result.harmonyHearts,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: statusColor,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          (isHardcore && !_hasInspectedCurrent)
                              ? Icons.lock_outline
                              : (isPassing ? Icons.verified : Icons.favorite),
                          size: 15,
                          color: statusColor,
                        ),
                      ],
                    ),
                    Text(
                      (isHardcore && !_hasInspectedCurrent)
                          ? "TAP CHECK 🔍"
                          : widget.result.harmonyStatusText,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 6),

          // Row 2: Pastel Progress Bar or Pro Visual Prompt
          if (!isHardcore || _hasInspectedCurrent)
            _buildPastelProgressBar(maxDev, threshold, statusColor, isPassing)
          else
            Container(
              height: 14,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFFFEBF0),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                "PRO MODE ✨ • SEALS: ${widget.remainingSeals == 3 ? '❤️❤️❤️' : (widget.remainingSeals == 2 ? '❤️❤️🖤' : '❤️🖤🖤')} • TAP CHECK 🔍",
                style: const TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                  color: Color(0xFFFF5D8F),
                ),
              ),
            ),

          const SizedBox(height: 6),

          // Row 3: Item Status Chips (Shown only when Assist Cues are ON)
          if (widget.showAssistCues) ...[
            _buildItemBreakdownChips(),
            const SizedBox(height: 6),
          ],

          // Row 4: Toolbar with Pinned Seal / Validate Button (NEVER scrolls away!)
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      // Assist Cues / Pro toggle button
                      _toolIconBtn(
                        widget.showAssistCues ? Icons.visibility : Icons.visibility_off,
                        widget.showAssistCues ? "Cues" : "Pro",
                        !widget.showAssistCues,
                        widget.onToggleAssistCues,
                        accentColor: const Color(0xFFFF5D8F),
                      ),
                      const SizedBox(width: 4),
                      _toolIconBtn(
                        Icons.layers_outlined,
                        "Ghost",
                        widget.showGhostGuides,
                        widget.onToggleGhosts,
                      ),
                      const SizedBox(width: 4),
                      _toolIconBtn(
                        Icons.linear_scale,
                        "Laser",
                        widget.showLaserLevel,
                        widget.onToggleLaser,
                      ),
                      const SizedBox(width: 4),
                      _toolIconBtn(
                        Icons.zoom_in,
                        "Loupe",
                        widget.showMagnifier,
                        widget.onToggleMagnifier,
                      ),
                      const SizedBox(width: 4),
                      _toolIconBtn(
                        Icons.list_alt,
                        "List",
                        _isInspectorExpanded,
                        () {
                          setState(() => _isInspectorExpanded = !_isInspectorExpanded);
                        },
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(width: 8),

              // PINNED Seal / Validate Button with Candy Crush styling (ALWAYS VISIBLE!)
              if (isHardcore && (!_hasInspectedCurrent || !isPassing)) ...[
                if (_failedValidationCount >= 1 || widget.pawsAssistActive) ...[
                  OutlinedButton.icon(
                    onPressed: widget.onTogglePawsAssist,
                    icon: const Text("🐾", style: TextStyle(fontSize: 14)),
                    label: Text(
                      widget.pawsAssistActive ? "HINTS ON" : "PAWS ASSIST",
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFFFF0055),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: widget.pawsAssistActive ? const Color(0xFFFFE6EC) : Colors.white,
                      side: const BorderSide(color: Color(0xFFFF5D8F), width: 1.5),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                ElevatedButton.icon(
                  onPressed: _runHardcoreValidation,
                  icon: const Icon(Icons.search, size: 16),
                  label: const Text(
                    "CHECK ACCURACY",
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFF70A6),
                    foregroundColor: Colors.white,
                    elevation: 3,
                    shadowColor: const Color(0xFFFF70A6).withValues(alpha: 0.4),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
              ]
              else
                // Seal Button (Normal mode or Hardcore validated & passing)
                ElevatedButton(
                  onPressed: isPassing
                      ? widget.onValidateAndSeal
                      : () {
                          HapticsManager().deviationWarning();
                          final failingItem = widget.level.items.firstWhere(
                            (item) => !item.calculateDeviation().isWithinTenthPercent,
                            orElse: () => widget.level.items.first,
                          );
                          final m = failingItem.calculateDeviation();

                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: const Color(0xFFFF5D8F),
                              behavior: SnackBarBehavior.floating,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              content: Text(
                                "Deviation ${maxDev.toStringAsFixed(3)}% > 0.100%!\nFix ${failingItem.title}: ${m.primaryDiagnosticMessage}",
                                style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                              ),
                              duration: const Duration(seconds: 3),
                            ),
                          );
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isPassing ? mintSuccess : const Color(0xFFFFD6E0),
                    foregroundColor: isPassing ? Colors.white : const Color(0xFF8A6B75),
                    elevation: isPassing ? 4 : 0,
                    shadowColor: mintSuccess.withValues(alpha: 0.5),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: isPassing ? mintSuccess : const Color(0xFFFFB4C8),
                        width: 1.5,
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(isPassing ? Icons.stars : Icons.lock_outline, size: 16),
                      const SizedBox(width: 5),
                      Text(
                        isPassing ? "SWEET! SEAL" : "LOCKED (>0.1%)",
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),

          if (_isInspectorExpanded) ...[
            const SizedBox(height: 8),
            _buildDetailedInspectorPanel(),
          ],
        ],
      ),
    );
  }

  Widget _buildItemBreakdownChips() {
    return SizedBox(
      height: 26,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: widget.level.items.length,
        separatorBuilder: (context, index) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final item = widget.level.items[index];
          final metrics = item.calculateDeviation();
          final isPerfect = metrics.isWithinTenthPercent;
          final isSelected = index == widget.selectedIndex;

          final chipColor = isPerfect
              ? const Color(0xFF06D6A0)
              : (isSelected ? const Color(0xFFFF5D8F) : const Color(0xFFFF9E79));

          return InkWell(
            onTap: () {
              HapticsManager().tickNudge();
              widget.onSelectIndex(index);
            },
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: isSelected ? chipColor.withValues(alpha: 0.2) : Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isSelected ? chipColor : chipColor.withValues(alpha: 0.5),
                  width: isSelected ? 1.8 : 1.0,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.label,
                    style: const TextStyle(fontSize: 11),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    isPerfect ? "✓" : metrics.primaryDiagnosticMessage,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: isPerfect ? FontWeight.bold : FontWeight.w600,
                      color: isPerfect ? const Color(0xFF06D6A0) : const Color(0xFF4A343D),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDetailedInspectorPanel() {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFFCCD5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "SWEET HARMONY DIAGNOSTICS",
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
              color: Color(0xFFFF5D8F),
            ),
          ),
          const SizedBox(height: 6),
          ...widget.level.items.asMap().entries.map((entry) {
            final idx = entry.key;
            final item = entry.value;
            final m = item.calculateDeviation();
            final isSel = idx == widget.selectedIndex;

            return InkWell(
              onTap: () {
                HapticsManager().tickNudge();
                widget.onSelectIndex(idx);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Icon(
                      m.isWithinTenthPercent ? Icons.favorite : Icons.favorite_border,
                      size: 13,
                      color: m.isWithinTenthPercent ? const Color(0xFF06D6A0) : const Color(0xFFFF5D8F),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      "${item.label} ${item.title}",
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
                        color: const Color(0xFF2E2028),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      m.primaryDiagnosticMessage,
                      style: TextStyle(
                        fontSize: 10,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.bold,
                        color: m.isWithinTenthPercent ? const Color(0xFF06D6A0) : const Color(0xFFFF70A6),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildPastelProgressBar(double current, double target, Color glowColor, bool isPassing) {
    final ratio = (current / 1.5).clamp(0.0, 1.0);

    return Column(
      children: [
        Stack(
          children: [
            Container(
              height: 7,
              width: double.infinity,
              decoration: BoxDecoration(
                color: const Color(0xFFFFEBF0),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            FractionallySizedBox(
              widthFactor: (target / 1.5).clamp(0.05, 1.0),
              child: Align(
                alignment: Alignment.centerRight,
                child: Container(
                  width: 3,
                  height: 11,
                  decoration: BoxDecoration(
                    color: const Color(0xFF06D6A0),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
            FractionallySizedBox(
              widthFactor: ratio,
              child: Container(
                height: 7,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [const Color(0xFFFF85A1), glowColor],
                  ),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _toolIconBtn(
    IconData icon,
    String label,
    bool isActive,
    VoidCallback onTap, {
    Color? accentColor,
  }) {
    final activeBg = accentColor ?? const Color(0xFFFF70A6);

    return InkWell(
      onTap: () {
        HapticsManager().tickNudge();
        onTap();
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: isActive ? activeBg : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isActive ? activeBg : const Color(0xFFFFCCD5),
            width: 1.2,
          ),
          boxShadow: [
            if (isActive)
              BoxShadow(
                color: activeBg.withValues(alpha: 0.3),
                blurRadius: 4,
              ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: isActive ? Colors.white : const Color(0xFF8A6B75),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.bold,
                color: isActive ? Colors.white : const Color(0xFF4A343D),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

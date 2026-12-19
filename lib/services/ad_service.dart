import 'dart:async';
import 'package:flutter/material.dart';
import 'storage_manager.dart';
import 'haptics_manager.dart';
import 'audio_manager.dart';

/// Centralized AdMob & In-App Purchase Service
class AdService {
  static final AdService _instance = AdService._internal();
  factory AdService() => _instance;
  AdService._internal();

  /// Keep false until the app is verified in AdMob & StoreKit/Play Billing
  /// SDKs are wired. Prevents simulated ads/IAP from triggering App Store rejection.
  static const bool kEnableAdMobMonetization = false;

  final StorageManager _storage = StorageManager();
  final HapticsManager _haptics = HapticsManager();
  final AudioManager _audio = AudioManager();

  late final ValueNotifier<bool> adsActiveNotifier =
      ValueNotifier<bool>(kEnableAdMobMonetization && _storage.adsEnabled);

  void refreshAdState() {
    adsActiveNotifier.value = kEnableAdMobMonetization && _storage.adsEnabled;
  }

  /// Displays the interactive "Remove Ads Forever (\$2.99)" VIP Store Dialog
  Future<bool> showRemoveAdsDialog(BuildContext context) async {
    final isLight = _storage.isLightTheme;
    final primaryTextColor = isLight ? const Color(0xFF1E2235) : Colors.white;
    final subTextColor = isLight ? const Color(0xFF6B728E) : Colors.white70;

    _haptics.tickNudge();
    _audio.playClick();

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        backgroundColor: isLight ? Colors.white : const Color(0xFF1E2130),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFFD166), Color(0xFFFF9E00)],
                ),
                shape: BoxShape.circle,
              ),
              child: const Text("👑", style: TextStyle(fontSize: 20)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "VIP Ad-Free Pass",
                    style: TextStyle(
                      color: primaryTextColor,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    "One-Time Lifetime Unlock",
                    style: TextStyle(
                      color: const Color(0xFFFF9E00),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildPerkRow("🚫", "Zero Bottom Banners", "Completely eliminates bottom ads from all screens.", primaryTextColor, subTextColor),
            const SizedBox(height: 10),
            _buildPerkRow("⚡", "Zero Game-Over Popups", "Never see an interstitial ad when a round ends.", primaryTextColor, subTextColor),
            const SizedBox(height: 10),
            _buildPerkRow("↩️", "Instant Free Undo Moves", "Rewind moves freely without waiting for rewarded video ads.", primaryTextColor, subTextColor),
            const SizedBox(height: 10),
            _buildPerkRow("🏆", "Exclusive VIP Badge", "Display VIP Gold status on your home screen profile.", primaryTextColor, subTextColor),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isLight ? const Color(0xFFF4F6FB) : const Color(0xFF13151F),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isLight ? const Color(0xFFE5E9F2) : const Color(0xFF2C314A),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    "Lifetime Price",
                    style: TextStyle(color: subTextColor, fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  const Text(
                    "\$2.99 USD",
                    style: TextStyle(
                      color: Color(0xFF06D6A0),
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              // Simulated Restore Purchase
              _storage.setAdsRemoved(true);
              refreshAdState();
              Navigator.of(ctx).pop(true);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text("✅ Purchases Restored: VIP Ad-Free Activated!"),
                  duration: Duration(seconds: 2),
                  backgroundColor: Color(0xFF06D6A0),
                ),
              );
            },
            child: Text(
              "Restore",
              style: TextStyle(color: subTextColor, fontSize: 12),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFFD166),
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
            onPressed: () async {
              // Simulated purchase completion
              await _storage.setAdsRemoved(true);
              refreshAdState();
              _haptics.levelMasteredRhythm();
              _audio.playSuccess();
              if (ctx.mounted) {
                Navigator.of(ctx).pop(true);
              }
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text("🎉 Thank you! Ads permanently removed. Enjoy VIP status!"),
                    duration: Duration(seconds: 3),
                    backgroundColor: Color(0xFFFF0055),
                  ),
                );
              }
            },
            child: const Text(
              "Remove Ads (\$2.99)",
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );

    return result ?? false;
  }

  static Widget _buildPerkRow(
    String icon,
    String title,
    String desc,
    Color titleColor,
    Color descColor,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(icon, style: const TextStyle(fontSize: 16)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(color: titleColor, fontSize: 12, fontWeight: FontWeight.bold),
              ),
              Text(
                desc,
                style: TextStyle(color: descColor, fontSize: 10.5),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Rewarded Ad Trigger for Undo feature
  Future<void> showRewardedAd(
    BuildContext context, {
    required VoidCallback onRewardEarned,
  }) async {
    if (!kEnableAdMobMonetization) {
      _haptics.tickNudge();
      _audio.playClick();
      onRewardEarned();
      return;
    }

    final isLight = _storage.isLightTheme;

    // If ads are removed or disabled, reward is granted immediately!
    if (!_storage.adsEnabled || _storage.isAdsRemoved) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("👑 VIP Perk: Instant Undo Granted!"),
          duration: Duration(seconds: 1),
          backgroundColor: Color(0xFF06D6A0),
        ),
      );
      onRewardEarned();
      return;
    }

    _haptics.tickNudge();
    _audio.playClick();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _RewardedAdModal(
        isLight: isLight,
        onWatchComplete: () {
          Navigator.of(ctx).pop();
          onRewardEarned();
        },
        onRemoveAdsTap: () async {
          Navigator.of(ctx).pop();
          final bought = await showRemoveAdsDialog(context);
          if (bought) {
            onRewardEarned();
          }
        },
      ),
    );
  }

  /// Shows an occasional interstitial on game over when ads are enabled
  void maybeShowGameOverInterstitial(BuildContext context) {
    if (!kEnableAdMobMonetization || !_storage.adsEnabled || _storage.isAdsRemoved) return;

    // Show simulated interstitial overlay
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _InterstitialAdModal(
        isLight: _storage.isLightTheme,
      ),
    );
  }
}

/// Simulated Rewarded Ad Player Modal
class _RewardedAdModal extends StatefulWidget {
  final bool isLight;
  final VoidCallback onWatchComplete;
  final VoidCallback onRemoveAdsTap;

  const _RewardedAdModal({
    required this.isLight,
    required this.onWatchComplete,
    required this.onRemoveAdsTap,
  });

  @override
  State<_RewardedAdModal> createState() => _RewardedAdModalState();
}

class _RewardedAdModalState extends State<_RewardedAdModal> {
  int _secondsLeft = 3;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() {
        if (_secondsLeft > 1) {
          _secondsLeft--;
        } else {
          _timer?.cancel();
          _secondsLeft = 0;
        }
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLight = widget.isLight;
    final primaryText = isLight ? const Color(0xFF1E2235) : Colors.white;

    return AlertDialog(
      backgroundColor: isLight ? Colors.white : const Color(0xFF1A1D2B),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  "ADVERTISEMENT",
                  style: TextStyle(color: Colors.amber, fontSize: 9, fontWeight: FontWeight.w900),
                ),
              ),
              Text(
                _secondsLeft > 0 ? "Reward in ${_secondsLeft}s" : "Reward Ready! ✓",
                style: TextStyle(
                  color: _secondsLeft > 0 ? Colors.grey : const Color(0xFF06D6A0),
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            height: 130,
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF3A1C71), Color(0xFFD76D77), Color(0xFFFFAF7B)],
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text("🎮", style: TextStyle(fontSize: 40)),
                  SizedBox(height: 4),
                  Text(
                    "Bento Chef: Master Recipe",
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14),
                  ),
                  Text(
                    "Discover the latest puzzles • Tap to install",
                    style: TextStyle(color: Colors.white70, fontSize: 10),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: widget.onRemoveAdsTap,
                  child: const Text(
                    "Remove Ads (\$2.99)",
                    style: TextStyle(color: Color(0xFFFF9E00), fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _secondsLeft == 0 ? const Color(0xFF06D6A0) : Colors.grey,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _secondsLeft == 0 ? widget.onWatchComplete : null,
                child: Text(
                  _secondsLeft == 0 ? "Claim Undo ➔" : "Wait ${_secondsLeft}s",
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Simulated Interstitial Ad on Game Over
class _InterstitialAdModal extends StatefulWidget {
  final bool isLight;
  const _InterstitialAdModal({required this.isLight});

  @override
  State<_InterstitialAdModal> createState() => _InterstitialAdModalState();
}

class _InterstitialAdModalState extends State<_InterstitialAdModal> {
  int _countdown = 2;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() {
        if (_countdown > 0) {
          _countdown--;
        } else {
          _timer?.cancel();
        }
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: widget.isLight ? Colors.white : const Color(0xFF1B1E2E),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    "ADVERTISEMENT",
                    style: TextStyle(color: Colors.amber, fontSize: 9, fontWeight: FontWeight.w900),
                  ),
                ),
                if (_countdown == 0)
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  )
                else
                  Text(
                    "Skip in ${_countdown}s",
                    style: const TextStyle(color: Colors.grey, fontSize: 11),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              height: 180,
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF11998E), Color(0xFF38EF7D)],
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text("🍱", style: TextStyle(fontSize: 48)),
                    SizedBox(height: 8),
                    Text(
                      "BentoFlex Kitchen Master",
                      style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      "Sharpen your culinary perfectionism!",
                      style: TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: () async {
                    Navigator.of(context).pop();
                    await AdService().showRemoveAdsDialog(context);
                  },
                  child: const Text(
                    "Remove Ads Forever (\$2.99)",
                    style: TextStyle(color: Color(0xFFFF9E00), fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
                if (_countdown == 0)
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFF0055),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text("Continue ➔", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Persistent Standard 50-pixel AdMob Banner Strip
class AdMobBannerWidget extends StatelessWidget {
  const AdMobBannerWidget({super.key});

  @override
  Widget build(BuildContext context) {
    if (!AdService.kEnableAdMobMonetization) {
      return const SizedBox.shrink();
    }
    final adService = AdService();
    return ValueListenableBuilder<bool>(
      valueListenable: adService.adsActiveNotifier,
      builder: (context, adsActive, _) {
        if (!adsActive) {
          return const SizedBox.shrink();
        }

        final isLight = StorageManager().isLightTheme;
        final bg = isLight ? const Color(0xFFE8EEF8) : const Color(0xFF161926);
        final borderCol = isLight ? const Color(0xFFCCD5E6) : const Color(0xFF282C40);
        final textColor = isLight ? const Color(0xFF1E2235) : Colors.white;

        return Container(
          height: 48,
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: bg,
            border: Border(top: BorderSide(color: borderCol, width: 1)),
          ),
          child: Row(
            children: [
              // AD Badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.amber.shade700,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  "Ad",
                  style: TextStyle(color: Colors.black, fontSize: 9, fontWeight: FontWeight.w900),
                ),
              ),
              const SizedBox(width: 8),

              // Ad Icon
              const Text("🍱", style: TextStyle(fontSize: 18)),
              const SizedBox(width: 8),

              // Ad Headline
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "BentoFlex Pro Edition",
                      style: TextStyle(color: textColor, fontSize: 11, fontWeight: FontWeight.bold),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const Text(
                      "Shape & pack delicious combos now!",
                      style: TextStyle(color: Colors.grey, fontSize: 9.5),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),

              // Install Button
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF06D6A0),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () {},
                child: const Text("INSTALL", style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900)),
              ),
              const SizedBox(width: 4),

              // Close / Remove Ads Button
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 16, color: Colors.grey),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                tooltip: "Remove Ads",
                onPressed: () => adService.showRemoveAdsDialog(context),
              ),
            ],
          ),
        );
      },
    );
  }
}

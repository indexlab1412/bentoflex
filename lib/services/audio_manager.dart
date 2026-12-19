import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'storage_manager.dart';

class BgmTrack {
  final String id;
  final String title;
  final String subtitle;
  final String emoji;
  final String assetPath;

  const BgmTrack({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.emoji,
    required this.assetPath,
  });
}

/// Audio manager providing satisfying mechanical ticks, lock chimes, completion sounds,
/// and selectable relaxing pastel background music.
class AudioManager {
  static final AudioManager _instance = AudioManager._internal();
  factory AudioManager() => _instance;
  AudioManager._internal();

  static const List<BgmTrack> bgmTracks = [
    BgmTrack(
      id: 'sweet_harmony',
      title: 'Sweet Harmony',
      subtitle: '120 BPM • Upbeat Kitchen Pop',
      emoji: '🍱',
      assetPath: 'audio/bgm_sweet_harmony.wav',
    ),
    BgmTrack(
      id: 'sushi_rush',
      title: 'Tokyo Sushi Rush',
      subtitle: '132 BPM • Energetic Arcade Synth',
      emoji: '🍣',
      assetPath: 'audio/bgm_sushi_rush.wav',
    ),
    BgmTrack(
      id: 'zen_garden',
      title: 'Matcha Zen Garden',
      subtitle: '90 BPM • Peaceful Koto & Marimba',
      emoji: '🍵',
      assetPath: 'audio/bgm_zen_garden.wav',
    ),
    BgmTrack(
      id: 'midnight_izakaya',
      title: 'Midnight Lo-Fi Izakaya',
      subtitle: '100 BPM • Chill Jazz-Hop Rhodes',
      emoji: '🏮',
      assetPath: 'audio/bgm_midnight_izakaya.wav',
    ),
  ];

  bool _isSoundEnabled = true;
  bool _isMusicEnabled = true;
  bool _syncedFromStorage = false;

  void _syncPreferencesIfNeeded() {
    if (_syncedFromStorage) return;
    final storage = StorageManager();
    if (storage.isInitialized) {
      _isMusicEnabled = storage.isMusicEnabled;
      _isSoundEnabled = storage.isSoundEnabled;
      _syncedFromStorage = true;
    }
  }

  bool get isSoundEnabled {
    _syncPreferencesIfNeeded();
    return _isSoundEnabled;
  }

  set isSoundEnabled(bool val) {
    _isSoundEnabled = val;
    _syncedFromStorage = true;
    unawaited(StorageManager().setSoundEnabled(val));
  }

  bool get isMusicEnabled {
    _syncPreferencesIfNeeded();
    return _isMusicEnabled;
  }

  set isMusicEnabled(bool val) {
    _isMusicEnabled = val;
    _syncedFromStorage = true;
    unawaited(StorageManager().setMusicEnabled(val));
  }

  String get currentBgmAsset => StorageManager().selectedBgmTrack;

  AudioPlayer? _bgmPlayer;
  bool _isBgmPlaying = false;
  bool _isBgmInitializing = false;
  bool _isManuallyPaused = false;
  StreamSubscription<void>? _bgmCompleteSub;
  StreamSubscription<PlayerState>? _bgmStateSub;
  DateTime _lastBgmCheck = DateTime.fromMillisecondsSinceEpoch(0);

  // Dedicated single-instance SFX player with non-ducking audio focus so SFX never mutes BGM
  AudioPlayer? _sfxPlayer;
  final List<AudioPlayer> _chimePool = [];
  int _chimePoolIndex = 0;
  DateTime _lastClickTime = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastSnapTime = DateTime.fromMillisecondsSinceEpoch(0);

  AudioContext _buildAudioContext({required bool requestFocus}) {
    return AudioContext(
      android: AudioContextAndroid(
        isSpeakerphoneOn: false,
        stayAwake: false,
        contentType: AndroidContentType.music,
        usageType: AndroidUsageType.game,
        audioFocus: requestFocus ? AndroidAudioFocus.gain : AndroidAudioFocus.none,
      ),
      iOS: AudioContextIOS(
        category: AVAudioSessionCategory.ambient,
        options: const {AVAudioSessionOptions.mixWithOthers},
      ),
    );
  }

  Future<void> _initBgmPlayerIfNeeded() async {
    if (_bgmPlayer != null || _isBgmInitializing) return;
    _isBgmInitializing = true;
    try {
      final ctx = _buildAudioContext(requestFocus: true);
      try {
        await AudioPlayer.global.setAudioContext(ctx);
      } catch (e) {
        debugPrint('AudioContext setup: $e');
      }
      final player = AudioPlayer();
      try {
        await player.setAudioContext(ctx);
      } catch (_) {}
      await player.setReleaseMode(ReleaseMode.loop);
      await player.setVolume(0.55); // Pleasant upbeat ambient volume

      _bgmStateSub?.cancel();
      _bgmStateSub = player.onPlayerStateChanged.listen((state) {
        _isBgmPlaying = state == PlayerState.playing;
      });

      // Safeguard loop: if ReleaseMode.loop ever stops on Web/iOS, restart seamlessly
      _bgmCompleteSub?.cancel();
      _bgmCompleteSub = player.onPlayerComplete.listen((_) async {
        _isBgmPlaying = false;
        if (isMusicEnabled && !_isManuallyPaused) {
          try {
            await player.play(AssetSource(currentBgmAsset));
            _isBgmPlaying = true;
          } catch (e) {
            debugPrint('BGM loop recovery error: $e');
          }
        }
      });

      _bgmPlayer = player;
    } finally {
      _isBgmInitializing = false;
    }
  }

  /// Start background music (upbeat groove loop)
  Future<void> startBgm() async {
    if (!isMusicEnabled) return;
    _isManuallyPaused = false;
    try {
      await _initBgmPlayerIfNeeded();
      final player = _bgmPlayer;
      if (player != null) {
        if (player.state == PlayerState.playing) {
          _isBgmPlaying = true;
          return; // Seamless continuation
        }
        await player.setReleaseMode(ReleaseMode.loop);
        await player.setVolume(0.55);
        await player.play(AssetSource(currentBgmAsset));
        _isBgmPlaying = true;
      }
    } catch (e) {
      debugPrint('BGM error: $e');
    }
  }

  /// Periodically verifies BGM hasn't silently stopped or been blocked by Web/iOS autoplay
  Future<void> ensureBgmPlaying() async {
    if (!isMusicEnabled || _isManuallyPaused || _isBgmInitializing) return;
    final now = DateTime.now();
    final cooldownMs = kIsWeb ? 10000 : 3000;
    if (now.difference(_lastBgmCheck).inMilliseconds < cooldownMs) return;
    _lastBgmCheck = now;

    if (_bgmPlayer == null || _bgmPlayer!.state != PlayerState.playing) {
      await resumeBgm();
    }
  }

  /// Pause background music
  Future<void> pauseBgm() async {
    _isManuallyPaused = true;
    try {
      if (_bgmPlayer != null && (_isBgmPlaying || _bgmPlayer!.state == PlayerState.playing)) {
        await _bgmPlayer!.pause();
        _isBgmPlaying = false;
      }
    } catch (e) {
      debugPrint('BGM pause error: $e');
    }
  }

  /// Resume background music
  Future<void> resumeBgm() async {
    if (!isMusicEnabled) return;
    _isManuallyPaused = false;
    try {
      await _initBgmPlayerIfNeeded();
      final player = _bgmPlayer;
      if (player == null) return;
      if (player.state == PlayerState.playing) {
        _isBgmPlaying = true;
        return;
      }
      if (player.state == PlayerState.paused) {
        await player.resume();
        if (player.state == PlayerState.playing) {
          _isBgmPlaying = true;
          return;
        }
      }
      await player.play(AssetSource(currentBgmAsset));
      _isBgmPlaying = true;
    } catch (e) {
      debugPrint('BGM resume error: $e');
    }
  }

  /// Stop background music
  Future<void> stopBgm() async {
    _isManuallyPaused = true;
    try {
      if (_bgmPlayer != null) {
        await _bgmPlayer!.stop();
        _isBgmPlaying = false;
      }
    } catch (e) {
      debugPrint('BGM stop error: $e');
    }
  }

  /// Toggle background music
  Future<void> toggleMusic() async {
    isMusicEnabled = !isMusicEnabled;
    if (isMusicEnabled) {
      await startBgm();
    } else {
      await stopBgm();
    }
  }

  /// Switch active BGM track (validated against allowlist)
  Future<void> setBgmTrack(String assetPath) async {
    final isValid = bgmTracks.any((t) => t.assetPath == assetPath);
    if (!isValid) return;
    await StorageManager().setSelectedBgmTrack(assetPath);
    if (isMusicEnabled) {
      try {
        await _initBgmPlayerIfNeeded();
        final player = _bgmPlayer;
        if (player != null) {
          await player.stop();
          _isManuallyPaused = false;
          await player.setReleaseMode(ReleaseMode.loop);
          await player.setVolume(0.55);
          await player.play(AssetSource(assetPath));
          _isBgmPlaying = true;
        }
      } catch (e) {
        debugPrint('BGM switch error: $e');
      }
    }
  }

  /// Toggle sound effects
  void toggleSound() {
    isSoundEnabled = !isSoundEnabled;
  }

  Future<void> _playAsset(String path, {double volume = 0.9}) async {
    unawaited(ensureBgmPlaying());
    if (!isSoundEnabled) return;
    try {
      if (_sfxPlayer == null) {
        final sfx = AudioPlayer();
        try {
          await sfx.setAudioContext(_buildAudioContext(requestFocus: false));
          await sfx.setPlayerMode(PlayerMode.lowLatency);
        } catch (_) {}
        _sfxPlayer = sfx;
      }
      if (!kIsWeb) {
        await _sfxPlayer!.stop();
      }
      await _sfxPlayer!.setVolume(volume);
      await _sfxPlayer!.play(AssetSource(path));
    } catch (e) {
      try {
        await SystemSound.play(SystemSoundType.click);
      } catch (_) {}
    }
  }

  /// Dedicated round-robin chime pool (mediaPlayer mode) so row-clear & obstacle chimes
  /// never get interrupted by rapid clicks/snaps or dropped by low-latency SoundPool limits.
  Future<void> _playChimeAsset(String path, {double volume = 1.0}) async {
    unawaited(ensureBgmPlaying());
    if (!isSoundEnabled) return;
    try {
      if (_chimePool.isEmpty) {
        for (var i = 0; i < 3; i++) {
          final p = AudioPlayer();
          try {
            await p.setAudioContext(_buildAudioContext(requestFocus: false));
            await p.setPlayerMode(PlayerMode.mediaPlayer);
            await p.setReleaseMode(ReleaseMode.stop);
          } catch (_) {}
          _chimePool.add(p);
        }
      }
      final player = _chimePool[_chimePoolIndex % _chimePool.length];
      _chimePoolIndex = (_chimePoolIndex + 1) % _chimePool.length;
      await player.setVolume(volume);
      await player.play(AssetSource(path));
    } catch (e) {
      await _playAsset(path, volume: volume);
    }
  }

  /// Fired on micro-nudge, fine control touch, or button press.
  Future<void> playClick() async {
    final now = DateTime.now();
    if (now.difference(_lastClickTime).inMilliseconds < 40) return;
    _lastClickTime = now;
    await _playAsset('audio/click.wav', volume: 0.95);
  }

  /// Fired on snap to detent or angle lock.
  Future<void> playSnap() async {
    final now = DateTime.now();
    if (now.difference(_lastSnapTime).inMilliseconds < 40) return;
    _lastSnapTime = now;
    await _playAsset('audio/snap.wav', volume: 1.0);
  }

  /// Fired when item achieves ≤ 0.100% precision.
  Future<void> playLock() async {
    await _playChimeAsset('audio/lock.wav', volume: 1.0);
  }

  /// Fired on level validation or row/column clear success.
  Future<void> playSuccess() async {
    await _playChimeAsset('audio/success.wav', volume: 1.0);
  }

  /// Distinct chime when Wasabi rocks are crushed
  Future<void> playWasabiClearChime() async {
    await _playChimeAsset('audio/chime_wasabi.wav', volume: 1.0);
  }

  /// Distinct chime when Phantom Rival blocks are purged/banished
  Future<void> playPhantomClearChime() async {
    await _playChimeAsset('audio/chime_phantom.wav', volume: 1.0);
  }

  /// Distinct chime when Frozen Soy Glaze is cracked/shattered
  Future<void> playGlazeClearChime() async {
    await _playChimeAsset('audio/chime_glaze.wav', volume: 1.0);
  }

  /// Distinct chime when a Spicy Chili Bomb is defused
  Future<void> playChiliDefuseChime() async {
    await _playChimeAsset('audio/chime_chili.wav', volume: 1.0);
  }

  /// Squeak sound for cloth wiping smudges
  Future<void> playWipeSqueak() async {
    await playClick();
  }

  /// Rejection wobble sound when item placed out of order or wrong slot
  Future<void> playRejectionWobble() async {
    await playClick();
  }

  /// Perfect alignment snap with pitch-scaling combo chime note
  Future<void> playComboSnap(int comboCount) async {
    await playLock();
  }

  /// Water rinse swish sound for cloth
  Future<void> playRinseWater() async {
    await playClick();
  }

  /// Fly buzz / re-dirty alert sound
  Future<void> playFlyBuzz() async {
    await playClick();
  }

  /// Warm chord resolution when anxiety drops and puzzle completes
  Future<void> playWarmReliefChord() async {
    await playSuccess();
  }

  /// Heartbeat audio pulse under high anxiety
  Future<void> playHeartbeat() async {
    await playClick();
  }
}

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

void main() {
  final audioDir = Directory('assets/audio');
  if (!audioDir.existsSync()) {
    audioDir.createSync(recursive: true);
  }

  // 1. Click (tactile mechanical click)
  final clickBytes = generateClick();
  File('assets/audio/click.wav').writeAsBytesSync(clickBytes);

  // 2. Snap (crisp tactile detent snap)
  final snapBytes = generateSnap();
  File('assets/audio/snap.wav').writeAsBytesSync(snapBytes);

  // 3. Lock (sweet crystal chime C5+G5+E6)
  final lockBytes = generateLock();
  File('assets/audio/lock.wav').writeAsBytesSync(lockBytes);

  // 4. Success (ascending fanfare C5-E5-G5-C6)
  final successBytes = generateSuccess();
  File('assets/audio/success.wav').writeAsBytesSync(successBytes);

  // 5. Sweet Harmony BGM (16-second loop at standard 44.1kHz stereo)
  final bgmBytes = generateSweetHarmonyBgm();
  File('assets/audio/bgm_sweet_harmony.wav').writeAsBytesSync(bgmBytes);

  // 5b. Additional selectable BGM tracks (16-second stereo loops)
  File('assets/audio/bgm_sushi_rush.wav').writeAsBytesSync(generateSushiRushBgm());
  File('assets/audio/bgm_zen_garden.wav').writeAsBytesSync(generateZenGardenBgm());
  File('assets/audio/bgm_midnight_izakaya.wav').writeAsBytesSync(generateMidnightIzakayaBgm());

  // 6. Obstacle-specific clear chimes
  File('assets/audio/chime_wasabi.wav').writeAsBytesSync(generateWasabiChime());
  File('assets/audio/chime_phantom.wav').writeAsBytesSync(generatePhantomChime());
  File('assets/audio/chime_glaze.wav').writeAsBytesSync(generateGlazeChime());
  File('assets/audio/chime_chili.wav').writeAsBytesSync(generateChiliChime());
}

Uint8List createWav(List<double> leftSamples, List<double>? rightSamples, int sampleRate) {
  final isStereo = rightSamples != null;
  final numChannels = isStereo ? 2 : 1;
  final numFrames = leftSamples.length;
  final subchunk2Size = numFrames * numChannels * 2; // 16-bit PCM = 2 bytes per sample
  final chunkSize = 36 + subchunk2Size;

  final bytes = ByteData(44 + subchunk2Size);
  // RIFF header
  bytes.setUint8(0, 0x52); // 'R'
  bytes.setUint8(1, 0x49); // 'I'
  bytes.setUint8(2, 0x46); // 'F'
  bytes.setUint8(3, 0x46); // 'F'
  bytes.setUint32(4, chunkSize, Endian.little);
  bytes.setUint8(8, 0x57);  // 'W'
  bytes.setUint8(9, 0x41);  // 'A'
  bytes.setUint8(10, 0x56); // 'V'
  bytes.setUint8(11, 0x45); // 'E'

  // fmt chunk
  bytes.setUint8(12, 0x66); // 'f'
  bytes.setUint8(13, 0x6D); // 'm'
  bytes.setUint8(14, 0x74); // 't'
  bytes.setUint8(15, 0x20); // ' '
  bytes.setUint32(16, 16, Endian.little); // Subchunk1Size (16 for PCM)
  bytes.setUint16(20, 1, Endian.little);  // AudioFormat (1 = PCM)
  bytes.setUint16(22, numChannels, Endian.little);
  bytes.setUint32(24, sampleRate, Endian.little);
  bytes.setUint32(28, sampleRate * numChannels * 2, Endian.little); // ByteRate
  bytes.setUint16(32, numChannels * 2, Endian.little);             // BlockAlign
  bytes.setUint16(34, 16, Endian.little);                          // BitsPerSample

  // data chunk
  bytes.setUint8(36, 0x64); // 'd'
  bytes.setUint8(37, 0x61); // 'a'
  bytes.setUint8(38, 0x74); // 't'
  bytes.setUint8(39, 0x61); // 'a'
  bytes.setUint32(40, subchunk2Size, Endian.little);

  // Write PCM samples
  int offset = 44;
  for (int i = 0; i < numFrames; i++) {
    double l = leftSamples[i].clamp(-1.0, 1.0);
    int intSampleL = (l * 32767).round();
    bytes.setInt16(offset, intSampleL, Endian.little);
    offset += 2;

    if (isStereo) {
      double r = rightSamples[i].clamp(-1.0, 1.0);
      int intSampleR = (r * 32767).round();
      bytes.setInt16(offset, intSampleR, Endian.little);
      offset += 2;
    }
  }

  return bytes.buffer.asUint8List();
}

Uint8List generateClick() {
  const sampleRate = 44100;
  final duration = 0.04; // 40ms
  final numSamples = (sampleRate * duration).round();
  final samples = List<double>.filled(numSamples, 0.0);

  for (int i = 0; i < numSamples; i++) {
    final t = i / sampleRate;
    final env = math.exp(-t * 90.0);
    final wave = math.sin(2 * math.pi * 950 * t) * 0.6 + math.sin(2 * math.pi * 1800 * t) * 0.4;
    samples[i] = (wave * env * 0.9).clamp(-1.0, 1.0);
  }
  return createWav(samples, null, sampleRate);
}

Uint8List generateSnap() {
  const sampleRate = 44100;
  final duration = 0.09; // 90ms
  final numSamples = (sampleRate * duration).round();
  final samples = List<double>.filled(numSamples, 0.0);

  for (int i = 0; i < numSamples; i++) {
    final t = i / sampleRate;
    final env = math.exp(-t * 50.0);
    final wave = math.sin(2 * math.pi * 520 * t) * 0.7 + math.sin(2 * math.pi * 1400 * t) * 0.3;
    samples[i] = (wave * env * 0.95).clamp(-1.0, 1.0);
  }
  return createWav(samples, null, sampleRate);
}

Uint8List generateLock() {
  const sampleRate = 44100;
  final duration = 0.45; // 450ms
  final numSamples = (sampleRate * duration).round();
  final samples = List<double>.filled(numSamples, 0.0);

  // C5 (523.25) + G5 (783.99) + E6 (1318.5) chime
  for (int i = 0; i < numSamples; i++) {
    final t = i / sampleRate;
    final env = math.exp(-t * 8.0);
    final tone1 = math.sin(2 * math.pi * 523.25 * t);
    final tone2 = math.sin(2 * math.pi * 783.99 * t) * 0.7;
    final tone3 = math.sin(2 * math.pi * 1318.5 * t) * 0.4;
    samples[i] = ((tone1 + tone2 + tone3) / 2.1 * env * 0.9).clamp(-1.0, 1.0);
  }
  return createWav(samples, null, sampleRate);
}

Uint8List generateSuccess() {
  const sampleRate = 44100;
  final duration = 0.9; // 900ms
  final numSamples = (sampleRate * duration).round();
  final samples = List<double>.filled(numSamples, 0.0);

  final notes = [
    {'time': 0.00, 'freq': 523.25}, // C5
    {'time': 0.12, 'freq': 659.25}, // E5
    {'time': 0.24, 'freq': 783.99}, // G5
    {'time': 0.36, 'freq': 1046.50}, // C6
  ];

  for (int i = 0; i < numSamples; i++) {
    final t = i / sampleRate;
    double sampleVal = 0.0;
    for (final n in notes) {
      final noteStart = n['time'] as double;
      final f = n['freq'] as double;
      if (t >= noteStart) {
        final noteT = t - noteStart;
        final env = math.exp(-noteT * 5.0);
        final chime = math.sin(2 * math.pi * f * noteT) * 0.8 +
                      math.sin(4 * math.pi * f * noteT) * 0.2;
        sampleVal += chime * env * 0.4;
      }
    }
    samples[i] = sampleVal.clamp(-1.0, 1.0);
  }
  return createWav(samples, null, sampleRate);
}

Uint8List _generateArpeggioChime(List<(double, double)> notes, {double duration = 0.75, double decay = 6.5, double overtoneMix = 0.25, bool addLowPunch = false}) {
  const sampleRate = 44100;
  final numSamples = (sampleRate * duration).round();
  final samples = List<double>.filled(numSamples, 0.0);

  for (int i = 0; i < numSamples; i++) {
    final t = i / sampleRate;
    double sampleVal = 0.0;
    if (addLowPunch && t < 0.09) {
      sampleVal += math.sin(2 * math.pi * 160.0 * t) * math.exp(-t * 38.0) * 0.45;
    }
    for (final (noteStart, f) in notes) {
      if (t >= noteStart) {
        final noteT = t - noteStart;
        final env = math.exp(-noteT * decay);
        final chime = math.sin(2 * math.pi * f * noteT) * (1.0 - overtoneMix) +
            math.sin(2 * math.pi * (f * 2.0) * noteT) * overtoneMix;
        sampleVal += chime * env * 0.42;
      }
    }
    samples[i] = sampleVal.clamp(-1.0, 1.0);
  }
  return createWav(samples, null, sampleRate);
}

Uint8List generateWasabiChime() => _generateArpeggioChime(
      const [(0.00, 587.33), (0.09, 739.99), (0.18, 880.00)], // D5 - F#5 - A5
      duration: 0.65,
      decay: 7.0,
      addLowPunch: true,
    );

Uint8List generatePhantomChime() => _generateArpeggioChime(
      const [(0.00, 659.25), (0.10, 830.61), (0.20, 987.77), (0.30, 1318.51)], // E5 - G#5 - B5 - E6
      duration: 0.85,
      decay: 5.2,
      overtoneMix: 0.35,
    );

Uint8List generateGlazeChime() => _generateArpeggioChime(
      const [(0.00, 1046.50), (0.07, 1318.51), (0.14, 1567.98), (0.21, 1975.53)], // C6 - E6 - G6 - B6
      duration: 0.70,
      decay: 7.5,
      overtoneMix: 0.40,
    );

Uint8List generateChiliChime() => _generateArpeggioChime(
      const [(0.00, 783.99), (0.08, 987.77), (0.16, 1174.66), (0.24, 1567.98)], // G5 - B5 - D6 - G6
      duration: 0.75,
      decay: 6.0,
      overtoneMix: 0.25,
    );

Uint8List generateSweetHarmonyBgm() {
  const sampleRate = 44100;
  const loopDuration = 16.0; // 16 seconds loop (8 bars at 120 BPM)
  final numSamples = (sampleRate * loopDuration).round();
  final leftSamples = List<double>.filled(numSamples, 0.0);
  final rightSamples = List<double>.filled(numSamples, 0.0);

  // 120 BPM: 0.5s per beat, 2.0s per bar
  // Chords progression across 8 bars (2 bars each, C - G - Am - F):
  final chordRoots = [
    130.81, // C3 (Bar 1-2, 0.0s - 4.0s)
    130.81,
    98.00,  // G2 (Bar 3-4, 4.0s - 8.0s)
    98.00,
    110.00, // A2 (Bar 5-6, 8.0s - 12.0s)
    110.00,
    87.31,  // F2 (Bar 7-8, 12.0s - 16.0s)
    87.31,
  ];

  // Upbeat melody events: (time in seconds, frequency in Hz)
  final upbeatMelody = [
    // Bar 1: C5 E5 G5 E5
    (0.00, 523.25), (0.25, 523.25), (0.50, 659.25), (1.00, 783.99), (1.50, 659.25), (1.75, 783.99),
    // Bar 2: C6 B5 G5 E5 G5
    (2.00, 1046.50), (2.50, 987.77), (3.00, 783.99), (3.50, 659.25), (3.75, 783.99),
    // Bar 3: D5 G5 B5 D6
    (4.00, 587.33), (4.25, 587.33), (4.50, 783.99), (5.00, 987.77), (5.50, 1174.66), (5.75, 987.77),
    // Bar 4: B5 A5 G5 D5 E5
    (6.00, 987.77), (6.50, 880.00), (7.00, 783.99), (7.50, 587.33), (7.75, 659.25),
    // Bar 5: E5 A5 C6 E6
    (8.00, 659.25), (8.25, 659.25), (8.50, 880.00), (9.00, 1046.50), (9.50, 1318.51), (9.75, 1046.50),
    // Bar 6: D6 C6 A5 G5 A5
    (10.00, 1174.66), (10.50, 1046.50), (11.00, 880.00), (11.50, 783.99), (11.75, 880.00),
    // Bar 7: F5 A5 C6 F6
    (12.00, 698.46), (12.25, 698.46), (12.50, 880.00), (13.00, 1046.50), (13.50, 1396.91), (13.75, 1046.50),
    // Bar 8: G6 E6 D6 C6
    (14.00, 1567.98), (14.50, 1318.51), (15.00, 1174.66), (15.50, 1046.50), (15.75, 1046.50),
  ];

  for (int i = 0; i < numSamples; i++) {
    final t = i / sampleRate;
    double sampleL = 0.0;
    double sampleR = 0.0;

    final barIndex = (t / 2.0).floor().clamp(0, 7);
    final rootFreq = chordRoots[barIndex];

    // 1. Driving Four-on-the-Floor Kick Drum (every 0.5s = beats 1, 2, 3, 4)
    final beatT = t % 0.5;
    if (beatT < 0.12) {
      final kickEnv = math.exp(-beatT * 32.0);
      final kickPitch = 140.0 * math.exp(-beatT * 40.0) + 45.0;
      final kick = math.sin(2 * math.pi * kickPitch * beatT) * kickEnv;
      sampleL += kick * 0.35;
      sampleR += kick * 0.35;
    }

    // 2. Crisp Upbeat Snare / Clap (on beats 2 & 4 -> t % 1.0 at 0.5)
    final snareBeatT = (t - 0.5) % 1.0;
    if (snareBeatT >= 0.0 && snareBeatT < 0.15) {
      final snareEnv = math.exp(-snareBeatT * 26.0);
      // Snare tone + noise
      final snareTone = math.sin(2 * math.pi * 185.0 * snareBeatT) * 0.5;
      final pseudoNoise = math.sin(i * 12.9898 + snareBeatT * 78.233).remainder(1.0);
      final snare = (snareTone + pseudoNoise * 0.6) * snareEnv;
      sampleL += snare * 0.22;
      sampleR += snare * 0.22;
    }

    // 3. Upbeat Hi-Hat (on offbeats -> 0.25, 0.75...)
    final hatBeatT = (t - 0.25) % 0.5;
    if (hatBeatT >= 0.0 && hatBeatT < 0.06) {
      final hatEnv = math.exp(-hatBeatT * 85.0);
      final pseudoNoise = math.sin(i * 93.123).remainder(1.0);
      final hat = pseudoNoise * hatEnv;
      sampleL += hat * 0.12;
      sampleR += hat * 0.12;
    }

    // 4. Bouncy Funky Synth Bassline (syncopated eighth notes)
    final bassSubBeat = (t % 0.25);
    final bassNoteIndex = ((t / 0.25).floor()) % 8;
    final bassPitchMultiplier = (bassNoteIndex == 0 || bassNoteIndex == 4) ? 1.0 :
                                (bassNoteIndex == 2 || bassNoteIndex == 6) ? 1.5 :
                                (bassNoteIndex == 3 || bassNoteIndex == 7) ? 2.0 : 1.25;
    final bassFreq = rootFreq * 0.5 * bassPitchMultiplier;
    final bassEnv = math.exp(-bassSubBeat * 14.0);
    // Warm saw/pulse bass
    final bass = (math.sin(2 * math.pi * bassFreq * bassSubBeat) * 0.7 +
                  math.sin(4 * math.pi * bassFreq * bassSubBeat) * 0.25) * bassEnv;
    sampleL += bass * 0.25;
    sampleR += bass * 0.25;

    // 5. Catchy Upbeat Synth Melody
    for (final note in upbeatMelody) {
      final noteStart = note.$1;
      final noteFreq = note.$2;
      if (t >= noteStart && t < noteStart + 0.35) {
        final noteT = t - noteStart;
        final melEnv = math.exp(-noteT * 7.5);
        // Playful bell-saw chime synth
        final melTone = math.sin(2 * math.pi * noteFreq * noteT) * 0.6 +
                        math.sin(4 * math.pi * noteFreq * noteT) * 0.25 +
                        math.sin(6 * math.pi * noteFreq * noteT) * 0.15;
        sampleL += melTone * melEnv * 0.22;
        sampleR += melTone * melEnv * 0.22;
      }
    }

    // Seamless loop fade
    double loopFade = 1.0;
    if (t < 0.05) loopFade = t / 0.05;
    if (t > loopDuration - 0.05) loopFade = (loopDuration - t) / 0.05;

    leftSamples[i] = (sampleL * loopFade).clamp(-0.95, 0.95);
    rightSamples[i] = (sampleR * loopFade).clamp(-0.95, 0.95);
  }

  return createWav(leftSamples, rightSamples, sampleRate);
}

/// Energetic 132 BPM arcade synth groove ("Tokyo Sushi Rush")
Uint8List generateSushiRushBgm() {
  const sampleRate = 44100;
  const loopDuration = 16.0;
  final numSamples = (sampleRate * loopDuration).round();
  final leftSamples = List<double>.filled(numSamples, 0.0);
  final rightSamples = List<double>.filled(numSamples, 0.0);

  // D minor -> Bb -> C -> A progression (arcade energy)
  final roots = [146.83, 146.83, 116.54, 116.54, 130.81, 130.81, 110.00, 110.00];
  final scale = [587.33, 659.25, 698.46, 880.00, 1046.50, 1174.66]; // D5 E5 F5 A5 C6 D6

  for (int i = 0; i < numSamples; i++) {
    final t = i / sampleRate;
    final barIdx = (t / 2.0).floor().clamp(0, 7);
    final root = roots[barIdx];

    double sampleL = 0.0;
    double sampleR = 0.0;

    // Punchy 132 BPM kick (0.4545s beat)
    const beatDur = 16.0 / 35.0;
    final beatT = t % beatDur;
    if (beatT < 0.11) {
      final env = math.exp(-beatT * 36.0);
      final pitch = 155.0 * math.exp(-beatT * 42.0) + 48.0;
      final kick = math.sin(2 * math.pi * pitch * beatT) * env * 0.34;
      sampleL += kick;
      sampleR += kick;
    }

    // Offbeat crisp hi-hat
    final hatT = (t + beatDur * 0.5) % beatDur;
    if (hatT < 0.05) {
      final hat = math.sin(i * 77.31).remainder(1.0) * math.exp(-hatT * 90.0) * 0.11;
      sampleL += hat;
      sampleR += hat;
    }

    // Syncopated octave bass
    final eighthT = t % (beatDur * 0.5);
    final step = (t / (beatDur * 0.5)).floor();
    final bassMult = (step % 2 == 0) ? 0.5 : 1.0;
    final bassFreq = root * bassMult;
    final bassEnv = math.exp(-eighthT * 12.0);
    final bass = (math.sin(2 * math.pi * bassFreq * eighthT) * 0.65 +
            math.sin(4 * math.pi * bassFreq * eighthT) * 0.25) *
        bassEnv *
        0.24;
    sampleL += bass;
    sampleR += bass;

    // Bright arcade bell arpeggio
    final arpStep = (t / (beatDur * 0.25)).floor();
    final arpT = t % (beatDur * 0.25);
    final noteFreq = scale[(arpStep + barIdx) % scale.length];
    final arpEnv = math.exp(-arpT * 11.0);
    final arp = (math.sin(2 * math.pi * noteFreq * arpT) * 0.7 +
            math.sin(2 * math.pi * noteFreq * 2.0 * arpT) * 0.2) *
        arpEnv *
        0.20;
    final pan = (arpStep % 2 == 0) ? 0.85 : 1.0;
    sampleL += arp * pan;
    sampleR += arp * (1.85 - pan);

    double loopFade = 1.0;
    if (t < 0.05) loopFade = t / 0.05;
    if (t > loopDuration - 0.05) loopFade = (loopDuration - t) / 0.05;
    leftSamples[i] = (sampleL * loopFade).clamp(-0.95, 0.95);
    rightSamples[i] = (sampleR * loopFade).clamp(-0.95, 0.95);
  }
  return createWav(leftSamples, rightSamples, sampleRate);
}

/// Calm 90 BPM Japanese pentatonic koto/marimba ("Matcha Zen Garden")
Uint8List generateZenGardenBgm() {
  const sampleRate = 44100;
  const loopDuration = 16.0;
  final numSamples = (sampleRate * loopDuration).round();
  final leftSamples = List<double>.filled(numSamples, 0.0);
  final rightSamples = List<double>.filled(numSamples, 0.0);

  // Pentatonic C major / A minor (C, D, E, G, A)
  final kotoNotes = [523.25, 587.33, 659.25, 783.99, 880.00, 1046.50, 783.99, 659.25];
  final padRoots = [130.81, 146.83, 164.81, 196.00]; // C3, D3, E3, G3

  for (int i = 0; i < numSamples; i++) {
    final t = i / sampleRate;
    final barIdx = (t / 4.0).floor().clamp(0, 3);
    final padFreq = padRoots[barIdx];

    // Warm breathing ambient pad
    final padEnv = 0.5 + 0.5 * math.sin(2 * math.pi * (t / 4.0));
    final pad = (math.sin(2 * math.pi * padFreq * t) * 0.55 +
            math.sin(2 * math.pi * (padFreq * 1.5) * t) * 0.3) *
        (0.10 + 0.06 * padEnv);

    // Gentle plucked koto/marimba every 0.5s
    final step = (t / 0.5).floor();
    final stepT = t % 0.5;
    final noteFreq = kotoNotes[(step * 3 + barIdx) % kotoNotes.length];
    final pluckEnv = math.exp(-stepT * 6.5);
    final pluck = (math.sin(2 * math.pi * noteFreq * stepT) * 0.75 +
            math.sin(2 * math.pi * noteFreq * 2.0 * stepT) * 0.20) *
        pluckEnv *
        0.22;

    // Soft wooden percussion tick every 1.0s
    final woodT = t % 1.0;
    final wood = woodT < 0.04
        ? math.sin(2 * math.pi * 420.0 * woodT) * math.exp(-woodT * 75.0) * 0.14
        : 0.0;

    double loopFade = 1.0;
    if (t < 0.08) loopFade = t / 0.08;
    if (t > loopDuration - 0.08) loopFade = (loopDuration - t) / 0.08;

    final l = (pad + pluck * 0.95 + wood) * loopFade;
    final r = (pad + pluck * 1.05 + wood) * loopFade;
    leftSamples[i] = l.clamp(-0.95, 0.95);
    rightSamples[i] = r.clamp(-0.95, 0.95);
  }
  return createWav(leftSamples, rightSamples, sampleRate);
}

/// Chill 100 BPM jazz-hop electric piano ("Midnight Lo-Fi Izakaya")
Uint8List generateMidnightIzakayaBgm() {
  const sampleRate = 44100;
  const loopDuration = 16.0;
  final numSamples = (sampleRate * loopDuration).round();
  final leftSamples = List<double>.filled(numSamples, 0.0);
  final rightSamples = List<double>.filled(numSamples, 0.0);

  // Jazz 7th chord voicings (Fmaj7 - Em7 - Dm7 - Cmaj7)
  final chords = [
    [174.61, 220.00, 261.63, 329.63], // Fmaj7
    [164.81, 196.00, 246.94, 293.66], // Em7
    [146.83, 174.61, 220.00, 261.63], // Dm7
    [130.81, 164.81, 196.00, 246.94], // Cmaj7
  ];

  for (int i = 0; i < numSamples; i++) {
    final t = i / sampleRate;
    final chordIdx = (t / 4.0).floor().clamp(0, 3);
    final chord = chords[chordIdx];
    final chordT = t % 2.0;

    // Warm electric piano chord swell
    final rhodesEnv = math.exp(-chordT * 1.4) * (1.0 - math.exp(-chordT * 35.0));
    double rhodes = 0.0;
    for (final f in chord) {
      rhodes += math.sin(2 * math.pi * f * t) * 0.25 +
          math.sin(2 * math.pi * f * 2.0 * t) * 0.05;
    }
    rhodes *= rhodesEnv * 0.28;

    // Soft lo-fi kick on 0.0 and 0.6s, snare on 0.8s
    final beatT = t % 1.0;
    double drums = 0.0;
    if (beatT < 0.09) {
      drums += math.sin(2 * math.pi * 65.0 * beatT) * math.exp(-beatT * 28.0) * 0.26;
    }
    if (beatT >= 0.5 && beatT < 0.6) {
      final st = beatT - 0.5;
      final noise = math.sin(i * 31.7).remainder(1.0);
      drums += (math.sin(2 * math.pi * 190.0 * st) * 0.3 + noise * 0.4) *
          math.exp(-st * 30.0) *
          0.14;
    }

    // Mellow sub bass
    final bass = math.sin(2 * math.pi * (chord[0] * 0.5) * t) * 0.16;

    double loopFade = 1.0;
    if (t < 0.06) loopFade = t / 0.06;
    if (t > loopDuration - 0.06) loopFade = (loopDuration - t) / 0.06;

    leftSamples[i] = ((rhodes + drums + bass) * loopFade).clamp(-0.95, 0.95);
    rightSamples[i] = ((rhodes * 0.96 + drums + bass) * loopFade).clamp(-0.95, 0.95);
  }
  return createWav(leftSamples, rightSamples, sampleRate);
}

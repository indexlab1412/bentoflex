# TidySync: 0.1% Perfection
### *The Ultra-Precision OCD Alignment Simulator for iOS & Android*

---

## 🌟 Overview

**TidySync** is a tactile, hyper-satisfying mobile game crafted specifically for perfectionists and people with OCD tendencies. Players encounter maddeningly chaotic, crooked, and misaligned scenarios—crooked museum portraits, jumbled drafting pens, misaligned CNC titanium blocks, out-of-order chromatic books, and loose circuit cables.

The twist? **There is zero mercy.** Standard puzzle games allow 5% to 10% leeway. In TidySync, **even a 0.101% deviation will fail inspection.** Every edge, angle, and gap must satisfy:
$$\text{Deviation} \le 0.100\%$$

---

## 🎮 Key Features & Mechanics

### 1. Dual-Tier Precision Control Architecture
Touchscreens suffer from finger contact patches (~8–12mm) and digitizer noise, making 0.1% sub-pixel alignment impossible with coarse thumbs alone. TidySync solves this with a **Dual-Tier Control System**:
- **Direct Canvas Gestures**: Fast drag-and-drop to place items in rough position with 120 FPS sub-pixel rendering.
- **Surgical Vernier Console**:
  - **Resolution Selector**: Switch step size between `1.0 px`, `0.1 px`, and `0.01 px`.
  - **Directional D-Pad**: Nudge `[▲]`, `[▼]`, `[◀]`, `[▶]` with micro-steps.
  - **Vernier Rotation Dial**: Rotate by `±1.0°`, `±0.1°`, and `±0.01°`.
  - **Zero-Tilt & 90° Snapping**: Instantly square elements to Cartesian axes.

### 2. Multi-Layer Tactile Haptic Feedback
Built using platform-native haptic drivers (`HapticFeedback` on iOS Taptic Engine and Android Linear Resonant Actuators):
- **`selectionClick()`**: Fired on every micro-nudge (0.1px step or rotation notch).
- **`lightImpact()`**: Fired when approaching within `< 1.0%` deviation.
- **`mediumImpact() + selectionClick()`**: Dual-tap lock when an individual item reaches `≤ 0.100%`.
- **`heavyImpact() Cascading Sequence`**: Rhythmic haptic celebration crescendo when sealing the level!
- Auditory fallback for desktop and web testing.

### 3. Real-Time Telemetry & Deviation HUD
- Real-time digital gauge computing Cartesian distance, angular error, and normalized reference scale:
  $$\text{Dev}_{pos} = \frac{\Delta d}{D_{norm}} \times 100\%$$
  $$\text{Dev}_{rot} = \frac{|\Delta \theta|}{360^\circ} \times 100\%$$
- Dynamic HUD changes from warning amber/red to pulsing neon emerald when all elements enter the Golden Zone ($\le 0.100\%$).
- "Seal Level" validation button is hardware-locked until all elements pass.

### 4. Precision Tools & Hardcore Mode
- **Hardcore Mode (Cues: ON / OFF)**: Toggle assist cues off to test pure eyesight and spatial intuition without vector arrows, distance tags, or spirit arcs!
- **Laser Level Line**: Continuous beam projecting collinearity across the board.
- **Ghost Silhouettes**: Toggleable pastel target blueprints.
- **Magnifier Reticle Loupe**: Draggable 3x / 5x optical inspection lens with crosshair markings to verify hairline seams.

---

## 🍬 The 6 Candy Crush Pastel Scenarios

1. **Pastel Kitty Gallery (🐱 Nursery Frames)**: Strawberry pink, lilac, and mint kitty portraits hung crookedly. Requires 0.00° leveling, matching waterline, and equal margins.
2. **Kawaii Stationery Box (✏️ Pastel Highlighters)**: Sweet milk highlighters, heart ruler, and macaron eraser arranged in strict ascending height gradient.
3. **Sweet Macaron Box (🧁 Patisserie Bento)**: Vanilla, pistachio, strawberry heart, and lavender french macarons fitted into a luxury confectionery gift tray.
4. **Rainbow Candy Bookshelf (📚 Fairy Tale Novels)**: Pastel volumes sorted by chromatic rainbow gradient with flush spines.
5. **Gummy Sweets Ribbon Box (🍬 Sugar Laces)**: Giant gummy bear hub with orthogonal strawberry, mint, and blueberry sugar lace ribbons.
6. **Music Box Blossom Gears (🌸 Sakura Melody)**: Rose gold and sakura blossom cogs meshed along radial pitch circles.
7. **Custom Sweet Sandbox (🧁)**: Procedurally generates messes with player-selected tolerances (0.500% down to 0.010% insanity).

---

## 📱 How to Run & Build

### Running Locally (Desktop / Web / Emulators)
```bash
# Test on Google Chrome
flutter run -d chrome

# Test on Windows Desktop
flutter run -d windows
```

### Building for Android (APK / App Bundle)
```bash
flutter build apk --release
# Output: build/app/outputs/flutter-apk/app-release.apk
```

### Building for iOS (Xcode Archive)
```bash
flutter build ipa --release
# Or open in Xcode:
open ios/Runner.xcworkspace
```

### Running Automated Test Suite
```bash
flutter test
```
*(All 9 precision math, threshold, and widget tests verified.)*

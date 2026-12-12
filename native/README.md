# Bass Cast: phone-as-pole prototype (native)

Goal of this cut: prove that an iPhone feels right as a bass rod and reel for a game running on a Mac. The gyro drives the cast and the rod tip, swipes crank the reel, and the Taptic Engine plays the line tension.

The older web/Tauri spike at the repo root is untouched. A web page can't drive the iPhone Taptic Engine, so this one is native.

## What's in here

| Path | What |
|---|---|
| `BassCastCore/` | Shared Swift package, builds and tests on macOS **and Linux**: wire protocol, latency stats, cast detector, lake map, largemouth AI, fight model, tension-to-haptic mapping, game session, simulated sonar, scripted test angler, replay tool `bc-replay`. Network.framework link code is compiled on Apple platforms only. |
| `Rod/` | `BassCastRod` iOS SwiftUI app: Core Motion at 100 Hz, Core Haptics (continuous tension player + transient events), hold-to-cast bail, swipe crank pad, drag slider, Bonjour browse + UDP, manual IP fallback. |
| `Lake/` | `Bass Cast Lake` macOS SwiftUI + SceneKit app: the lake, boat, rod/line/lure, bass, HUD (tension, drag, stamina, rod bend, livewell), Lowrance-style sonar (simulated), latency overlay + JSON export, keyboard fallback, CI proof mode. |
| `project.yml` | XcodeGen spec for both apps (`xcodegen generate`). |
| `tools/render_pipeline_video.py` | Renders `proof/gyro-to-haptic.mp4` from `bc-replay` output. |
| `proof/` | Click-path screenshots and the pipeline video, from CI. |
| `INSTALL.md` | Free install with a Personal Team, pairing, cable fallback. |
| `ASSETS.md` | Every asset and its license (all original). |

## How a frame flows

iPhone Core Motion (100 Hz) → `MotionPacket` (60 bytes, UDP) → Mac `GameSession.step` (cast detector / fish AI / `FightModel`) → `HapticMapping` → `HapticCommand` (45 bytes, UDP, sent back for every motion packet) → Core Haptics. Each packet carries its sender's monotonic timestamp and echoes the other side's last one, so both ends compute one-way latency as (RTT − remote hold time) / 2 without synced clocks.

## Feel model (all in BassCastCore, unit-tested)

- **Cast:** hold bail, swing back past ~52°, flick, release. Distance = f(peak forward angular velocity in the last 0.35 s): 2.5 rad/s → 4 m, 14 rad/s → 42 m. Aim = yaw change since the bail went down.
- **Fight:** fish distance vs line out gives stretch; stiffness falls with longer line and a higher rod; tension above the drag setting slips the spool; above 53.4 N (12 lb line) for 0.25 s breaks off; under 1 N for 2 s shakes off; stamina drains under load; land at < 2.5 m with stamina < 30%.
- **Haptics:** intensity 0.18→1 and sharpness 0.25→0.85 with tension / line strength; pulse rate 2→18 Hz as the load climbs to the drag setting; sharp transient on hookset; a falling four-beat pattern on break-off; double tap on a bite.
- **Bass:** hold on cover (weed bed, dock, drop-off, timber), shallower at dawn (fixed 7:00 AM in this cut), notice a lure within 7 m, follow, then strike or refuse depending on how natural the retrieve speed is. Seeded RNG, so every run with the same seed and input repeats exactly.

## Build and test

```sh
swift test --package-path native/BassCastCore                     # macOS or Linux
swift run --package-path native/BassCastCore bc-replay out.csv     # pipeline replay to CSV
cd native && xcodegen generate && open BassCast.xcodeproj           # apps
```

CI (`.github/workflows/native.yml`) builds the iOS app for devices (unsigned) and the simulator, the Mac app universal and ad-hoc signed, runs the tests on macOS and Linux, and uploads artifacts only.

## Real vs simulated

- **Real:** both apps' code, the wire protocol, the UDP/Bonjour link (exercised over loopback in CI), the fight model, the haptic mapping, the Mac rendering.
- **Simulated:** in CI there is no iPhone, so the Mac screenshots use a scripted angler that sends real UDP packets over loopback (flagged "simulated" in every packet and on screen). The latency numbers from CI are loopback numbers, not Wi-Fi. The sonar is drawn from game state and says so. The pipeline video is a replay of a simulated phone trace. The iPhone screenshot is the simulator in preview mode (no motion sensors or Taptic Engine there).

Out of scope for this cut: tournament mode, other lakes, smallmouth, weather, leaderboards, online features, App Store / TestFlight, notarization.

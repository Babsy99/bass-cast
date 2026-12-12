# Assets and licenses (native/)

Everything in `native/` is original to this repo. There is no third-party art, audio, font or model.

| Asset | What it is | Source | License |
|---|---|---|---|
| Lake, shore, trees, weed bed, dock, buoys, timber, boat, angler, rod, line, lure, bass | SceneKit primitives (planes, boxes, cylinders, cones, spheres, pyramids, torus) and one generated height-field mesh for the lake bottom, built in code in `Lake/LakeScene.swift` | Made here | Same as the repo |
| Floating structure labels | `SCNText` with the macOS system font (rendered at runtime, not bundled) | Apple system font, used by the OS | Not redistributed |
| Sonar panel, HUD, rod bend gauge | SwiftUI `Canvas` drawing in `Lake/HUDView.swift` | Made here | Same as the repo |
| iPhone UI icons | SF Symbols (`fish.fill`, `arrow.triangle.2.circlepath`) rendered by the OS | Apple, system-provided | Used under Apple's SF Symbols terms; not redistributed |
| Haptic patterns | Numeric patterns in `BassCastCore/Sources/BassCastCore/Haptics.swift` | Made here | Same as the repo |
| `proof/gyro-to-haptic.mp4` | Chart video rendered with matplotlib + ffmpeg from `bc-replay` output | Made here | Same as the repo |
| `proof/*.png` | Screenshots of these apps captured in CI | Made here | Same as the repo |

Tools used at build time only (not shipped): Xcode, XcodeGen (MIT), Swift toolchain (Apache 2.0), matplotlib (PSF-style), numpy (BSD), ffmpeg (LGPL/GPL, used as a command-line tool).

Place names are made up ("Lantern Hollow Lake" is fictional).

# DroneGuardian

Flight-control app for the **DJI Mini 2 SE + RC-N1** remote. Live camera feed, camera presets, monocular obstacle-distance estimation, and an anti-crash system that warns, brakes and hovers when something gets too close - including aborting RTH when an obstacle is in the way.

## Platforms

| Platform | Status | Deliverable |
|---|---|---|
| Android (Kotlin, MSDK 4.18) | Built locally | `android/app/build/outputs/apk/debug/app-debug.apk` |
| iOS (Swift, MSDK 4.16) | Sources + CI workflow | Unsigned `.ipa` produced by GitHub Actions on macOS runners (sideloadable on Windows via Sideloadly/AltStore) |

The user has no Mac, so iOS is shipped as sources plus a CI workflow instead of a locally built binary.

## Features

- Live video feed from the aircraft camera (DJI codec manager)
- Virtual sticks (pitch/roll/yaw/throttle) with 10-20 Hz send rate
- Camera presets (video/photo/QuickShot/gimbal/exposure) loaded from `shared/camera-presets.json`
- Gimbal control (pitch setpoints)
- Photo capture
- RTH with obstacle guard (aborts when nearest obstacle < 3 m)
- Anti-crash: pop-up warning at 12 m, brake + hover at 6 m
- Hybrid detection: fast on-device object detection every frame + OpenRouter vision model for semantic refinement
- Monocular distance estimation via pinhole model (`d = f_px * H_m / h_px`)
- Flight corridor derived from gimbal pitch (horizon..nadir)

## Detection pipeline

1. Local detector (ML Kit on Android / Vision on iOS) returns bounding boxes.
2. Each box is converted to a distance estimate using the pinhole model and the object's real height (from `shared/drone-profile.json` priors).
3. The corridor (flight path in the image) filters out off-path objects.
4. Every 1.5 s (0.5 s in critical state) a frame is sent to OpenRouter; the model returns labels + distances.
5. Local and LLM distances are fused (safer = smaller wins when they disagree by > 40%).
6. `AntiCrashController` state machine with hysteresis drives WARN / CRITICAL and the brake flag.

## Repository layout

```
drone-guardian/
  shared/                 single source of truth (drone-profile.json, camera-presets.json)
  core/                   reference JS implementation of detection logic + tests
  ios/                    Swift app (XcodeGen project.yml + sources)
  android/                Kotlin/Gradle app (MSDK 4.18)
  docs/                   this documentation
  .github/workflows/      ios-build.yml (macOS runner -> unsigned .ipa)
```

## Building Android

Requirements: JDK 17, Android SDK (platform android-34, build-tools 34.0.0), Gradle 8.11.

```
cd drone-guardian/android
# set JAVA_HOME to JDK 17
gradle assembleDebug
```

Output: `android/app/build/outputs/apk/debug/app-debug.apk`

Before running, fill in `app/src/main/res/values/strings.xml`:
- `dji_app_key` - your DJI SDK app key
- `openrouter_api_key` - your OpenRouter key (or leave empty and route through a relay server)

## Building iOS (no Mac needed)

1. Push this repo to GitHub.
2. The workflow `.github/workflows/ios-build.yml` runs on a `macos-latest` runner.
3. It generates the Xcode project with XcodeGen, installs pods, builds an unsigned `.ipa`.
4. Download the artifact from the Actions run.
5. Sideload on Windows with Sideloadly or AltStore.

Secrets to set in the GitHub repo: `DJISDK_APP_KEY`, `OPENROUTER_API_KEY` (optional).

## Key parameters (shared)

| Parameter | Value |
|---|---|
| Warn distance | 12.0 m |
| Critical distance (brake) | 6.0 m |
| RTH abort distance | 3.0 m |
| LLM interval | 1500 ms (500 ms critical) |
| Min frame interval | 100 ms |
| Max boxes per frame | 8 |
| Unknown object size | 1.0 m |

## Camera math

DJI Mini 2 SE: 1/2.3" CMOS, focal 4.255 mm (24 mm eq), 83 deg diagonal FOV.
- 16:9 video: 1920x1080, hFov 71.9, vFov 44.3
- 4:3 photo: 4000x3000, hFov 71.9, vFov 56.2

Distance: `f_px = (H_px/2) / tan(vFov/2)` then `d = f_px * H_m / h_px`.

## Safety notes

- Virtual sticks are overridden by the physical RC-N1 sticks: brake only works while the pilot is not actively steering.
- Anti-crash brakes and hovers only - it never auto-lands or auto-returns.
- A single bad detection frame does not trigger braking (requires 2 consecutive critical frames).
- Missing measurements hold the current state; they never release the brake.

## License

MIT (adjust as needed).

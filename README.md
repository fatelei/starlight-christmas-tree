# Starlight Christmas Tree

Starlight Christmas Tree (星灯圣诞树) is a native macOS app that lets you use hand gestures to gather stardust, ornaments, and your photos into a Christmas tree. You can also control the scene with the mouse and record it as an MP4.

## Requirements

**macOS 14 or later on an Apple silicon Mac (ARM64).** Intel Macs are currently unsupported. The app previously compiled for x86_64, but launch, camera gestures, and recording have not been verified on Intel hardware.

## Download

[Download the latest macOS ARM64 ZIP](https://github.com/fatelei/starlight-christmas-tree/releases/latest/download/Starlight-Christmas-Tree-macOS-arm64.zip), extract it, and open **星灯圣诞树**. The distributed app is ad hoc signed and has not been notarized.

## Build and open

Install Xcode with the macOS SDK, then run these commands from the repository root in a native ARM64 terminal.

```sh
./scripts/build.sh
open "build/星灯圣诞树.app"
```

The build creates an ad hoc signed app for local use. The project uses Apple system frameworks and has no third-party dependencies.

## Use hand gestures

Click **开启摄像头** (Enable camera), grant camera access when prompted, and hold one hand in view.

| Gesture | Action |
| --- | --- |
| Make a fist | Gather the particles, ornaments, and photos into a Christmas tree. |
| Open your palm | Scatter the tree into a star field. |
| Move your hand horizontally | Rotate the scene. |
| Pinch your thumb and index finger | Enlarge a photo. Release and pinch again to close it. |

Without a camera, click **聚合** (Gather) or **散开** (Scatter), drag to rotate the scene, or click a photo to enlarge it.

## Add photos and record a video

Click **添加照片** (Add photos) to select up to 33 images. The app starts with illustrated sample cards. Imports remain available for the current app session.

Click **录制视频** (Record video), animate the scene, and click **停止录制** (Stop recording) to save a 1280 × 720 MP4. The export includes the scene and any photos you enlarge during the recording. Camera preview, interface controls, and audio are excluded.

The app uses Apple Vision to process camera frames locally. Camera frames and imported photos are never uploaded. If camera access was denied, enable it under **System Settings → Privacy & Security → Camera** and reopen the app.

## Generate scene previews

After building, run the executable with `--render-previews` to generate PNGs of the gathered and scattered scenes and check gesture debouncing without a camera.

```sh
mkdir -p build/previews
"build/星灯圣诞树.app/Contents/MacOS/StarlightNoel" --render-previews build/previews
```

## GitHub Actions

The [Build macOS ARM64 workflow](.github/workflows/macos-arm64.yml) runs on pushes to `main` and on pull requests. It checks the app signature and architecture, runs the preview checks, and uploads an ARM64 app archive under **Artifacts** on the workflow run page. These builds are ad hoc signed for local use.

Pushing a version tag such as `v1.2.0` runs the same ARM64 checks and publishes the verified ZIP as a [GitHub Release](https://github.com/fatelei/starlight-christmas-tree/releases).

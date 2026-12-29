<p align="center"><img src="Resources/Icon.png" width="80" alt="Depth Studio"></p>
<h1 align="center">Depth Studio · Real-time depth estimation for Mac</h1>
<p align="center"><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> · <a href="https://github.com/TensorFace/depth-studio/releases/latest"><strong>Download for macOS</strong></a></p>

**Depth Studio is a ready-to-use macOS app built with [Apple’s Depth Pro 2 model](https://github.com/apple-aiml-research/ml-depth-pro-2).** See a live depth map from your webcam, or open local photos and videos and export depth maps, overlays and side-by-side comparisons. Click a point to estimate its depth in meters.

Download the native SwiftUI app and choose a model in the built-in model manager. Core ML and Metal process frames locally on your Apple silicon Mac. No Python setup or compilation is required.

![Birds fly over a plaza in the original video on the left and the Depth Pro 2 S depth map on the right](docs/images/depth-studio-live-en.gif)

*We replayed [Apple’s sample video](https://github.com/apple-aiml-research/ml-depth-pro-2/blob/aa389cbb0b74341664ed663a0966c859905cd6c0/assets/example.mp4) at its original speed through Depth Studio’s live pipeline. Depth Pro 2 S ran at 640 × 360. The fountain appears in warm colors and the more distant buildings in blue. The GIF loops at about 15 fps.*

Depth Studio is an independent research app based on the [upstream Swift demo](https://github.com/apple-aiml-research/ml-depth-pro-2/tree/aa389cbb0b74341664ed663a0966c859905cd6c0/demo). It is not affiliated with or endorsed by Apple.

> **Research use only.** The [Apple model license](Licenses/LICENSE_MODEL) limits the models to non-commercial scientific research and academic development. It excludes product development and commercial use. Review the terms before downloading or using any model.

## Start a preview

1. On an Apple silicon Mac running macOS 15 or later, download the **arm64 ZIP** from [Releases](https://github.com/TensorFace/depth-studio/releases/latest). Unzip and move **Depth Studio.app** to Applications. The build is ad-hoc signed and has no Apple notarization. macOS may block it. You can also [build locally](#build-locally).
2. Open the app. The camera stays off. Select **Get Models** to download S and the focal length estimator (148 MB total) from [Apple on Hugging Face](https://huggingface.co/apple/DepthPro2-coreml). If your camera omits focal length, the estimator uses the first valid frames to infer it.
3. Choose your camera, model and resolution. Start with **S at 640 × 360**. For live preview, press **Start camera** and allow camera access. For a file, choose **Open image** or **Open video**. The globe menu in standby switches between English, Simplified Chinese and the system default.

Drag the divider to resize the two views. Double-click it to restore equal widths. Hover to inspect estimated depth in meters along the camera axis. Click to pin a pixel, then click again to clear it. A pin stays at the same image position as objects move. Values are estimates and can drift with focal length or scene content.

![Depth Studio for macOS showing a plaza and fountain beside the color depth map estimated by Depth Pro 2 B](docs/images/depth-studio-depth-pro-2-en.webp)

*Compare mode in Depth Studio. A test build used [Apple’s sample photo](https://github.com/apple-aiml-research/ml-depth-pro-2/blob/aa389cbb0b74341664ed663a0966c859905cd6c0/assets/example.jpg) as a camera frame. Depth Pro 2 B (1280 × 720) estimated a depth of 11.69 m at the pin on the fountain.*

| Action | Shortcut |
| --- | --- |
| Start / stop and release the models | ⌘ Return / ⌘ . |
| Pause / resume camera, keeping the last frame | Space |
| Compare / depth / overlay | 1 / 2 / 3 |
| Models / reset split | ⇧⌘ M / ⌘ 0 |
| Calibrate colors / re-estimate focal length | C / F |
| Mirror / grayscale / clear pin | M / G / X |

## Open and export local media

Drag one file onto the window or press **⌘ O**. Stop live capture first. File mode works without camera permission. Try a JPEG, PNG, HEIC, MP4 or MOV supported by macOS. You can also try Apple’s [sample photo](https://github.com/apple-aiml-research/ml-depth-pro-2/blob/aa389cbb0b74341664ed663a0966c859905cd6c0/assets/example.jpg) and [sample video](https://github.com/apple-aiml-research/ml-depth-pro-2/blob/aa389cbb0b74341664ed663a0966c859905cd6c0/assets/example.mp4).

For video, drag the timeline to seek, press **Space** to play or pause, and use **← / →** to step through frames. Press **1 / 2 / 3** to switch views. Choose **Export** in the upper right or press **⌘ E** to export the current view. **⇧⌘ W** returns to standby.

| Output | What the file contains |
| --- | --- |
| PNG | Depth, overlay or equal-width comparison of the photo or current video frame, without controls or pins |
| 16-bit PNG | Estimated depth in millimeters. Zero marks invalid pixels. Values above 65.535 m are clipped to 65535. |
| H.264 MP4 | Full video in depth, overlay or equal-width comparison mode. Each frame is processed with its original timing, even when preview runs slowly. Preview and export are silent. |

The full image fits within the selected model resolution. For example, a 4∶3 photo at 640 × 360 produces a 480 × 360 depth map or a 960 × 360 comparison. Export writes a temporary file and replaces the destination only on success. The source is protected.

## Models and privacy

The app processes frames on your Mac. It never uploads your images or videos. Camera frames stay in memory. File exports are saved only when you request them. Model downloads require a network connection. After setup, the preview works offline.

| Model | Download | Starting point |
| --- | ---: | --- |
| S + focal length estimator | 148 MB | Live preview |
| B | 197 MB | Compare detail against S |
| L | 933 MB | Slower, higher detail |
| H+ | 1.75 GB | Highest memory demand |

**Models** lets you download, select and remove optional packages. Each file is checked against a pinned byte count and SHA-256 digest before installation in `~/Library/Application Support/Depth Studio/Models/`. Download size differs from runtime memory. Start with S or B on a Mac with 16 GB of memory.

## Build locally

Install Xcode 16 or newer, or its Command Line Tools with Swift 6. The build and default tests run offline without models or camera access.

```sh
git clone https://github.com/TensorFace/depth-studio.git
cd depth-studio
./test.sh
./build.sh
open ".build/Depth Studio.app"
```

The tests check localization keys, format arguments and coordinate mapping through split, zoom and crop changes. To verify live capture, run a preview, pause, resume and stop. The app should return to standby with the camera off.

For an optional end-to-end test, install the base models and run `./test.sh --media /path/to/clip.mp4` with a short clip or image. It uses Core ML and removes its temporary exports when done.

## Licensing

[MIT](LICENSE) applies only to original Depth Studio contributions. [Apple software terms](Licenses/LICENSE), [model terms](Licenses/LICENSE_MODEL) and [third-party notices](Licenses/ACKNOWLEDGEMENTS) apply separately. See [NOTICE.md](NOTICE.md) for file origins and modifications. No model weights are included in the source or release archive.

Apple Machine Learning Research Model is licensed under the Apple Machine Learning Research Model License Agreement.

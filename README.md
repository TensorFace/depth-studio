<p align="center"><img src="Resources/Icon.png" width="80" alt="Depth Studio"></p>
<h1 align="center">Depth Studio · Real-time depth estimation for Mac</h1>
<p align="center"><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> · <a href="https://github.com/TensorFace/depth-studio/releases/latest"><strong>Download for macOS</strong></a></p>

**Depth Studio is a ready-to-use macOS app built with [Apple’s Depth Pro 2 model](https://github.com/apple-aiml-research/ml-depth-pro-2).** Use a single webcam to see a live depth map alongside the original image. Pause the preview and click a point to estimate its depth in meters.

Download the native SwiftUI app and choose a model in the built-in model manager. Core ML and Metal process frames locally on your Apple silicon Mac. No Python setup or compilation is required.

![Birds fly over a plaza in the original video on the left and the Depth Pro 2 S depth map on the right](docs/images/depth-studio-live-en.gif)

*We replayed [Apple’s sample video](https://github.com/apple-aiml-research/ml-depth-pro-2/blob/aa389cbb0b74341664ed663a0966c859905cd6c0/assets/example.mp4) at its original speed through Depth Studio’s live pipeline. Depth Pro 2 S ran at 640 × 360. The fountain appears in warm colors and the more distant buildings in blue. The GIF loops at about 15 fps.*

Depth Studio is an independent research app based on the [upstream Swift demo](https://github.com/apple-aiml-research/ml-depth-pro-2/tree/aa389cbb0b74341664ed663a0966c859905cd6c0/demo). It is not affiliated with or endorsed by Apple.

> **Research use only.** The [Apple model license](Licenses/LICENSE_MODEL) limits the models to non-commercial scientific research and academic development. It excludes product development and commercial use. Review the terms before downloading or using any model.

## Start a preview

1. On an Apple silicon Mac running macOS 15 or later, download the **arm64 ZIP** from [Releases](https://github.com/TensorFace/depth-studio/releases/latest). Unzip and move **Depth Studio.app** to Applications. The build is ad-hoc signed and has no Apple notarization. macOS may block it. You can also [build locally](#build-locally).
2. Open the app. The camera stays off. Select **Get Models** to download S and the focal length estimator (148 MB total) from [Apple on Hugging Face](https://huggingface.co/apple/DepthPro2-coreml). If your camera omits focal length, the estimator uses the first valid frames to infer it.
3. Choose your camera, model and resolution. Start with **S at 640 × 360**. Press **Start** and allow camera access. The globe menu in standby switches between English, Simplified Chinese and the system default.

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

## Models and privacy

The app processes frames on your Mac. It does not save or upload video. Model downloads require a network connection. After setup, the preview works offline.

| Model | Download | Starting point |
| --- | ---: | --- |
| S + focal length estimator | 148 MB | Live preview |
| B | 197 MB | Compare detail against S |
| L | 933 MB | Slower, higher detail |
| H+ | 1.75 GB | Highest memory demand |

**Models** lets you download, select and remove optional packages. Each file is checked against a pinned byte count and SHA-256 digest before installation in `~/Library/Application Support/Depth Studio/Models/`. Download size differs from runtime memory. Start with S or B on a Mac with 16 GB of memory.

## Build locally

Install Xcode 16 or newer, or its Command Line Tools with Swift 6. The build and tests run offline without models or camera access.

```sh
git clone https://github.com/TensorFace/depth-studio.git
cd depth-studio
./test.sh
./build.sh
open ".build/Depth Studio.app"
```

The tests check localization keys, format arguments and coordinate mapping through split, zoom and crop changes. To verify live capture, run a preview, pause, resume and stop. The app should return to standby with the camera off.

## Licensing

[MIT](LICENSE) applies only to original Depth Studio contributions. [Apple software terms](Licenses/LICENSE), [model terms](Licenses/LICENSE_MODEL) and [third-party notices](Licenses/ACKNOWLEDGEMENTS) apply separately. See [NOTICE.md](NOTICE.md) for file origins and modifications. No model weights are included in the source or release archive.

Apple Machine Learning Research Model is licensed under the Apple Machine Learning Research Model License Agreement.

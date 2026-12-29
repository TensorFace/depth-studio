<p align="center"><img src="Resources/Icon.png" width="80" alt="Depth Studio"></p>
<h1 align="center">Depth Studio · Mac 实时单目深度估计</h1>
<p align="center"><a href="README.md">English</a> · <strong>简体中文</strong> · <a href="https://github.com/TensorFace/depth-studio/releases/latest"><strong>下载 macOS 版</strong></a></p>

**Depth Studio 是一款基于 [Apple Depth Pro 2 模型](https://github.com/apple-aiml-research/ml-depth-pro-2) 开发的原生 macOS App，可直接下载使用。** 可用摄像头实时预览，也可导入本地图片和视频，导出深度图、叠加画面或左右对照视频。点击画面即可查看以米为单位的估计深度。

打开 App，下载基础模型即可开始预览，无需配置 Python 环境或自行编译。界面采用 SwiftUI，Core ML 和 Metal 在 Apple 芯片 Mac 上本地处理画面。

![鸟群飞过广场，左侧为原视频，右侧为 Depth Pro 2 S 实时生成的深度图](docs/images/depth-studio-live-zh-CN.gif)

*将 [Apple 示例视频](https://github.com/apple-aiml-research/ml-depth-pro-2/blob/aa389cbb0b74341664ed663a0966c859905cd6c0/assets/example.mp4) 按原速送入 Depth Studio 的实时推理流程，使用 Depth Pro 2 S，分辨率为 640 × 360。近处的喷泉呈暖色，较远的建筑呈蓝色。GIF 以约 15 帧/秒循环播放。*

Depth Studio 是基于[上游 Swift 示例](https://github.com/apple-aiml-research/ml-depth-pro-2/tree/aa389cbb0b74341664ed663a0966c859905cd6c0/demo) 独立开发的科研工具，与 Apple 无隶属关系，未经 Apple 背书。

> **模型仅限研究用途。** [Apple 模型许可](Licenses/LICENSE_MODEL)仅允许非商业科学研究和学术开发，禁止产品开发及商业使用。下载或使用模型前请阅读原文。

## 开始预览

1. 准备一台搭载 Apple 芯片、运行 macOS 15 或更高版本的 Mac。从 [发布页](https://github.com/TensorFace/depth-studio/releases/latest)下载 **arm64 ZIP**，解压后将 **Depth Studio.app** 拖入「应用程序」。下载包采用本机临时签名，未经 Apple 公证，macOS 可能会拦截。也可以[从源码构建](#从源码构建)。
2. 打开后相机保持关闭。点击「下载基础模型」，从 [Apple 在 Hugging Face 上的仓库](https://huggingface.co/apple/DepthPro2-coreml)下载 S 和焦距估计模型，共约 148 MB。相机没有提供焦距时，应用会用最初几帧有效画面估算焦距。
3. 选择摄像头、模型和分辨率，建议从 **S 和 640 × 360** 开始。实时预览时点击「启动相机」并允许相机访问。处理本地文件时，点击「打开图片」或「打开视频」。待机页右上角的地球菜单可以切换简体中文、英语或跟随系统。

拖动中线调整两边宽度，双击恢复等分。移动鼠标查看沿镜头朝向的估计深度，单位为米。单击固定测点，再次单击取消。测点固定在画面坐标上，物体移动时不会跟随。焦距和场景变化都会影响估计值。

![Depth Studio 在 macOS 上并排显示广场喷泉原图和 Depth Pro 2 B 估算的彩色深度图](docs/images/depth-studio-depth-pro-2-zh-CN.webp)

*Depth Studio 对照模式截图。测试版将 [Apple 仓库的示例照片](https://github.com/apple-aiml-research/ml-depth-pro-2/blob/aa389cbb0b74341664ed663a0966c859905cd6c0/assets/example.jpg) 作为相机帧输入，右侧是 Depth Pro 2 B 生成的深度图。分辨率为 1280 × 720 时，喷泉标记处的估计深度为 11.69 米。*

| 操作 | 快捷键 |
| --- | --- |
| 开始运行 / 停止并释放模型 | ⌘ Return / ⌘ . |
| 暂停并保留最后一帧 / 继续 | 空格 |
| 对照 / 深度 / 叠加 | 1 / 2 / 3 |
| 模型管理 / 恢复等分 | ⇧⌘ M / ⌘ 0 |
| 校准色阶 / 重新估计焦距 | C / F |
| 镜像 / 灰度 / 清除测点 | M / G / X |

## 本地图片与视频的导入导出

将单个文件拖入窗口，或按 **⌘ O** 打开。若正在使用相机，请先停止实时预览。文件模式无需相机权限，支持 macOS 能解码的 JPEG、PNG、HEIC、MP4、MOV 等。可以用 Apple 的[示例照片](https://github.com/apple-aiml-research/ml-depth-pro-2/blob/aa389cbb0b74341664ed663a0966c859905cd6c0/assets/example.jpg)和[示例视频](https://github.com/apple-aiml-research/ml-depth-pro-2/blob/aa389cbb0b74341664ed663a0966c859905cd6c0/assets/example.mp4)试用。

打开视频后，拖动进度条定位，按**空格键**播放或暂停，用 **← / →** 逐帧查看。按 **1 / 2 / 3** 切换视图。点击右上角「导出」选择格式，或按 **⌘ E** 导出当前视图。按 **⇧⌘ W** 返回待机页。

| 导出格式 | 文件内容 |
| --- | --- |
| PNG | 图片或视频当前帧的深度图、叠加图或等宽左右对照图，不含界面控件和测距标记 |
| 16 位 PNG | 每个像素保存以毫米表示的估计深度。0 表示无效，超过 65.535 米的数值记为 65535。 |
| H.264 MP4 | 导出整段深度、叠加或等宽左右对照视频。即使预览较慢，导出也会按原始时间戳逐帧处理。预览与导出均无声。 |

画面按原比例完整放进选定的模型分辨率。例如，选择 640 × 360 处理 4∶3 照片，可得到 480 × 360 的深度图或 960 × 360 的对照图。导出先写入临时文件，成功后才替换目标文件，原始素材受到保护。

## 模型与隐私

图片、视频和相机画面都在本机处理，不会上传。相机画面只保留在内存中，处理本地文件时仅在主动导出后保存结果。下载模型需要联网，准备好模型后可以离线预览。

| 模型 | 下载大小 | 选择建议 |
| --- | ---: | --- |
| S 和焦距估计模型 | 148 MB | 实时预览 |
| B | 197 MB | 与 S 对比细节 |
| L | 933 MB | 细节更多，速度较慢 |
| H+ | 1.75 GB | 内存需求最高 |

在「模型管理」里可以下载、切换和移除可选模型。应用按固定版本逐个核对文件大小和 SHA-256，再安装到 `~/Library/Application Support/Depth Studio/Models/`。运行时内存占用与下载大小不同，16 GB 内存的 Mac 建议先试 S 或 B。

## 从源码构建

安装 Xcode 16 或更高版本，或带 Swift 6 的命令行工具。构建和默认测试可以离线完成，无需模型和相机权限。

```sh
git clone https://github.com/TensorFace/depth-studio.git
cd depth-studio
./test.sh
./build.sh
open ".build/Depth Studio.app"
```

测试覆盖中英文文案、格式参数，以及分屏、缩放和裁切后的坐标映射。实机检查时，依次试用开始、暂停、继续和停止。停止后应回到待机页并关闭相机。

如需端到端测试，请先安装基础模型，再运行 `./test.sh --media /path/to/clip.mp4`，传入短视频或图片路径。测试会调用 Core ML，结束后自动清理临时导出文件。

## 许可

[MIT](LICENSE) 仅覆盖 Depth Studio 的原创部分。[Apple 软件许可](Licenses/LICENSE)、[模型许可](Licenses/LICENSE_MODEL)和[第三方声明](Licenses/ACKNOWLEDGEMENTS)分别适用。代码来源与改动见 [NOTICE.md](NOTICE.md)。源码和发布包均不包含模型权重。

Apple Machine Learning Research Model is licensed under the Apple Machine Learning Research Model License Agreement.

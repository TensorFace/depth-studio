# Depth Studio · Notices / 许可说明

Depth Studio is an independent research viewer. Apple does not sponsor or endorse this project.
Depth Studio 是独立开发的科研预览工具，与 Apple 无隶属关系，未经 Apple 背书。

- [MIT](LICENSE) covers original Depth Studio contributions only, including the SwiftUI interface, session orchestration, viewport, model manager, localization, scripts and documentation.
  MIT 仅覆盖本项目原创部分，包括 SwiftUI 界面、会话管理、视口、模型管理、国际化、脚本及文档。
- Apple software © 2026 Apple Inc. comes from the [Depth Pro 2 Swift demo](https://github.com/apple-aiml-research/ml-depth-pro-2/tree/aa389cbb0b74341664ed663a0966c859905cd6c0/demo/apple/Sources/demo). [Apple software terms](Licenses/LICENSE) apply to the upstream portions, including those in modified files. All Apple headers are retained.
  Apple 原代码及修改文件中的上游部分沿用原软件许可。下表列明来源和改动。

| Files in Sources/ | Changes / 改动 |
| --- | --- |
| DepthStream, GPU, MetricDepth, Metrics, ModelRunner, Preprocess | Unmodified / 原样保留 |
| Camera, FieldOfView, Worker | Capture lifecycle, FoV resources, file focal estimation and worker shutdown / 相机生命周期、视场角资源、文件焦距估计与线程退出 |
| Render, Resolution | Metal composition, viewport and resolution selection / Metal 渲染、视口与分辨率选择 |
| Turbo, Render | Turbo polynomial adapted for Swift and Metal. Copyright 2019 Google LLC, Apache 2.0 / Turbo 配色公式的 Swift 和 Metal 实现 |

See [upstream acknowledgements](Licenses/ACKNOWLEDGEMENTS) for the Apache 2.0 text and TIMM, Turbo and DINOv3 notices.
第三方声明与许可全文见上游致谢文件。

## Models / 模型

Apple Machine Learning Research Model is licensed under the Apple Machine Learning Research Model License Agreement.

[Model terms](Licenses/LICENSE_MODEL) apply separately. Only non-commercial scientific research and academic development are permitted. Commercial exploitation, product development and commercial services are excluded. Neither the repository nor release archive contains weights. On request the app downloads unmodified Core ML packages from [Apple](https://huggingface.co/apple/DepthPro2-coreml/tree/4e607a682f993bbf95035054fc78ba9ffc81faf2). Review the terms before downloading or using them.

模型适用独立的 Apple 研究模型许可，仅限非商业科学研究及学术开发，禁止商业利用、产品开发或用于商业服务。仓库与发布包均不含权重。用户主动下载时，应用从 Apple 的模型仓库获取未经修改的 Core ML 文件。下载或使用前请阅读许可原文。以上说明不替代各项原始许可。

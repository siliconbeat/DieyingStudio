# 叠映 · Dieying Studio

用 Mac 整理和编辑一组照片。从选片、单张调色、拼图、封面排字，到逐张检查分享时保留的信息，都能在同一个项目中完成。

A native macOS photo editor and local command-line tool for non-destructive editing, near-duplicate selection, group color matching and subject-aware collages. Built with SwiftUI, Core Image, Vision and ImageIO. No third-party dependencies.

**[拖动查看修图前后](https://siliconbeat.github.io/DieyingStudio/)** · [四组对比 GIF](#修图前后) · [安装](#安装)

![叠映编辑器，展示用三张示例插画制作的封面](Docs/editor.png)

**1.2.0** · macOS 14 及以上 · [智能整理](Docs/Smart.md) · [批处理指南](Docs/Batch.md) · [排版示例](Examples/story.json) · [局部修改示例](Examples/adjust.json) · [MIT 许可](LICENSE)

## 修图前后

从山湖倒影到刚出锅的桑拿鸡，四组实拍展示裁切和调色带来的变化。前两组上下对照，后两组左右对照。

[![山湖倒影、湖畔晨光、金顶楼阁、顺德桑拿湛江鸡的修图前后对比](showcase/media/comparison.gif)](https://siliconbeat.github.io/DieyingStudio/)

**[打开互动对比页](https://siliconbeat.github.io/DieyingStudio/)**，拖动滑杆看同一构图下的色调变化。点「原片与成片」再选「显示裁切框」，就能看到每张照片是怎么取景的。

[四组静态总览](showcase/media/overview.jpg) · [山湖倒影](showcase/media/lake.gif) · [湖畔晨光](showcase/media/light.gif) · [金顶楼阁](showcase/media/tower.gif) · [顺德桑拿湛江鸡](showcase/media/chicken.gif)

<details>
<summary>展开查看四张照片各自的裁切和调色 GIF</summary>

#### [山湖倒影](https://siliconbeat.github.io/DieyingStudio/#lake)

![山湖倒影的原片、裁切范围与成片](showcase/media/lake.gif)

#### [湖畔晨光](https://siliconbeat.github.io/DieyingStudio/#light)

![湖畔晨光的原片、裁切范围与成片](showcase/media/light.gif)

| [金顶楼阁](https://siliconbeat.github.io/DieyingStudio/#tower) | [顺德桑拿湛江鸡](https://siliconbeat.github.io/DieyingStudio/#chicken) |
| :---: | :---: |
| ![金顶楼阁的原片、裁切范围与成片](showcase/media/tower.gif) | ![顺德桑拿湛江鸡的原片、裁切范围与成片](showcase/media/chicken.gif) |

</details>

实拍照片仅供效果演示，均已缩小并移除拍摄信息。照片不适用项目的 MIT 代码许可。

## 安装

在 Mac 上准备好包含 macOS SDK 的 Xcode 和命令行工具，打开终端运行以下命令。

```sh
git clone https://github.com/siliconbeat/DieyingStudio.git
cd DieyingStudio
./build.sh
open "build/叠映.app"
```

将 `build/叠映.app` 拖到「应用程序」即可长期使用。完整构建包含中文界面、图标、照片选择器、项目包关联和命令行助手。脚本按当前 Mac 的架构编译并进行本机临时签名，未做 Apple 公证。重新构建前请先退出同一目录中的旧版。开发时也可以在 Xcode 打开 `Package.swift`。

## 智能整理

导入至少两张照片后，点击工具栏上的「智能整理」或按 ⇧⌘A。先预览，在当前面板中应用一次操作。按 ⌘Z 可以整次撤销。

![叠映按照片的构图和重点区域推荐拼图](Docs/smart.png)

| 功能 | 叠映会做什么 | 你可以调整什么 |
| --- | --- | --- |
| 相似筛选 | 比较原片，把相近画面分组，优先保留已勾选且有星标、细节清晰的照片 | 严格、标准、宽松三档，可换一张保留或跳过整组。只调整单张作品的勾选 |
| 统一色调 | 从已有调色出发，逐张平衡明暗、色温、色调和饱和度，为夜景等特殊光线减弱调整 | 并排预览，选择整组中值或参考图，设置强度、范围和排除项 |
| 拼图推荐 | 综合画幅、重点区域、清晰度和裁切损失，匹配格子并调整取景 | 自动选片或指定 2–9 张照片、画布比例和主图，可把备选一起加入 |

三个功能都在本机运行。智能整理可以用 [`cull`、`match`、`suggest`](Docs/Smart.md) 批量执行。命令默认只预览，显式指定输出时创建独立项目。1.1 的项目包可直接打开。

## 从一组照片开始

1. **导入。** 拖入文件、文件夹，或点「从照片图库选择」。文件夹只读取第一层。也可以先试首页的示例项目。原始文件会复制到本机项目，后续调整单独保存。
2. **选片。** 底部是素材，左侧是作品。一张素材可以出现在多张作品里。用「文件 → 导出素材总览」生成带编号的缩略图，排好版后再导出作品总览。每页最多 12 张，未勾选的候选作品也会出现。
3. **调色。** 选择暖食、蓝调、晴空等预设，或用「自动」分析原图亮度。可继续调节高光、阴影、白平衡、八色分区、曲线和细节。点滑杆数值重置单项，满意后可存为预设或同步给勾选的作品。
4. **构图。** 「新建拼图」保留原来的单张。16 种版式包含单张和最多九格的拼图。点格子换图，拖动取景，捏合缩放，还能旋转、矫正透视或调整分割比例。底部放大镜只改变查看倍率。
5. **标题。** 输入最多三行标题和一行副标题。用 Option + Return 换行，在画布上拖动调整文字高度。
6. **导出。** 用作品栏的清单按钮统一比例，调整顺序后按 ⌘E。小红书预设长边为 1920 像素，3:4 输出 1440 × 1920。长边改为 2880 时输出 2160 × 2880。预设保留作品各自的比例。

## 导出时保留哪些信息

每次打开导出面板都回到**社交分享**。切换图片格式或高清预设会保留本次选定的信息模式。点编辑器中的 ⓘ 可查看原片拍摄参数和定位状态。

| 模式 | 单张的拍摄时间、设备、镜头与曝光参数 | 单张的 GPS | 适用场景 |
| --- | --- | --- | --- |
| **社交分享** · `social` | 保留可用字段 | 移除 | 日常分享 |
| **摄影原片** · `original` | 保留可用字段 | 保留已有定位 | 个人归档，注意位置隐私 |
| **纯净图片** · `clean` | 移除 | 移除 | 只需要画面、尺寸和色彩信息 |

<img src="Docs/export.png" width="500" alt="社交分享模式下的导出检查和预计尺寸">

- 拼图和总览均不继承任何一张原片的拍摄信息或 GPS。原片缺少的信息不会自动补写。
- 三种模式都重新渲染画面。摄影原片模式按[字段清单](Sources/Dieying/Metadata.swift)写入信息，设备序列号、自由文本、厂商私有数据和旧缩略图均不复制。原始文件保存在项目中。
- 导出前会统计拍摄信息、定位、缺失信息、拼图和可能放大的作品数。导出后逐张回读尺寸、方向与元数据，整组检查通过后再生成成品目录。重名时追加编号，已有文件不被覆盖。
- 支持 JPEG、PNG、HEIC 与 sRGB、Display P3。选择原片长边时单张上限 8192 像素，拼图为 4096 像素。输出为 8 位 SDR 静态图像，不保留实况视频、景深、HDR 增益图或 RAW 传感器数据。
- **分享前请检查画面、文件名和标题。** 去除 GPS 后，店招、路牌、人脸等仍可能暴露信息。社交分享仍会保留可用的拍摄时间和机型。

## 使用脚本或本机助手

在「文件 → 复制项目编号」保存并复制当前项目的编号。命令行助手与桌面应用使用同一套渲染、项目读写和导出代码。可以先做总览，再按编号调整某一格，生成独立可编辑副本，最后检查和导出选中的作品。

```sh
batch="$PWD/build/叠映.app/Contents/Helpers/DieyingBatch"
"$batch" projects
"$batch" --help
```

[完整命令和 JSON 示例](Docs/Batch.md)涵盖新建项目、读取参数、自动调色、局部修改、拼图排版、预检和导出。应用本身不连接模型，不上传图片，没有账号或分析服务。使用外部助手时，交给助手的内容由该工具处理。

## 快捷键与存储

| 快捷键 | 功能 |
| --- | --- |
| ⌘I / ⇧⌘I | 导入文件 / 从照片图库选择 |
| ⌘L / ⌘O | 回项目库 / 打开项目包副本 |
| ⌘S / ⇧⌘S | 保存 / 备份含原片的项目包 |
| ⌘Z / ⇧⌘Z | 撤销 / 重做 |
| ⌘B / ⇧⌘B | 查看原图 / 滑动对比，保留构图并隐藏调色和文字 |
| ⌘D / ⌘J | 复制作品 / 新建拼图 |
| ⇧⌘A | 智能整理 |
| ⌘← / ⌘→ | 切换作品 |
| ⇧⌘F / ⌘E | 专注预览 / 导出 |

项目位于 `~/Library/Application Support/DieyingStudio/Projects`，自定义预设位于同级的 `Looks.json`。项目保存素材副本、当前及上一次写入的参数。会话中最多撤销 90 步。移除作品保留素材，移除项目会把整个项目移入废纸篓。系统照片选择器可能需要从 iCloud 下载所选照片，项目保存收到的静态图像版本。

**`.dieying` 备份包含所有原始素材和元数据，可能含定位信息。** 打开备份会在本机库新建副本。对外分享请使用导出的成品。

## 开发与测试

在有图形环境和 HEIC 编解码支持的 Mac 上运行。下面的测试自行绘制素材、写入模拟拍摄参数和虚构定位，无需访问照片图库。编辑器界面截图也使用绘制的示例素材。

```sh
./build.sh
qa="$(mktemp -d)"
./Tools/test.sh "$qa"
./Tools/smoke.sh "$PWD/build/叠映.app/Contents/Helpers/DieyingBatch" "$qa/Fixtures"
./Tools/review-test.sh
```

测试覆盖各版式、三种元数据模式与三种格式组合、相似组与手动保留、调色前后的实际亮度和色偏、主图分配、项目往返、局部修改、总览分页、取消和失败回滚。最后一条命令使用独立的 SwiftUI 窗口验证预览、应用、撤销、重做和保存。1.2.0 在 Apple 芯片 Mac 上用 Xcode 27.3 验证。

欢迎提交 Issue 和 Pull Request。请说明 macOS、Xcode 版本、操作步骤与预期结果。复现问题时优先使用合成素材，请勿上传个人照片、项目包或含精确定位的日志。

[MIT License](LICENSE) © 2026 siliconbeat

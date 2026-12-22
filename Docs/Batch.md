# 用 DieyingBatch 处理照片

`DieyingBatch` 随叠映一起构建。脚本和本机助手可以用它查看项目、做缩略图总览、创作可编辑的副本，再导出成品。程序不需要联网或模型密钥。下面的命令从仓库根目录运行，要求已执行 `./build.sh`。

## 跑通示例

下面使用测试脚本生成的九张插画。也可以把 `"$demo/Fixtures"` 换成自己的照片目录，示例方案至少需要三张素材。

```sh
batch="$PWD/build/叠映.app/Contents/Helpers/DieyingBatch"
demo="$(mktemp -d)"
./Tools/test.sh "$demo"
"$batch" create "$demo/Source.dieying" "$demo/Fixtures"
"$batch" inspect "$demo/Source.dieying"
"$batch" proof "$demo/Source.dieying" "$demo" assets
"$batch" compose "$demo/Source.dieying" Examples/story.json "$demo/Story.dieying"
"$batch" compose "$demo/Story.dieying" Examples/adjust.json "$demo/Revision.dieying"
"$batch" proof "$demo/Revision.dieying" "$demo" pages
"$batch" export "$demo/Revision.dieying" "$demo/out" --dry-run
"$batch" export "$demo/Revision.dieying" "$demo/out"
open "$demo"
```

`Story.dieying` 含三张作品，前两张已勾选。`Revision.dieying` 保持三张的顺序，只调整第一张的第二格、标题位置和第二张的调色。两个项目都能从桌面应用的「打开项目包」继续编辑。成品的实际目录见输出中的 `folder`。

## 智能整理

用 [智能整理指南](Smart.md) 中的命令对项目进行相似筛选、统一色调和拼图推荐。三个命令的素材编号与 `inspect` 一致。默认只预览，传入 `--output` 后才写入新项目。

## 已有项目

在桌面应用中点「文件 → 复制项目编号」，项目会先保存。把下方的 `<project>` 替换为这个编号或带引号的项目包路径。`projects` 可列出本机项目库中的编号和名称。

```text
projects
inspect <project> [--details]
proof <project> <output-folder> [assets|pages]
create <new.dieying> <file-or-folder> ...
compose <project> <plan.json> <new.dieying>
cull <project> [--level standard] [--keep 2,5] [--output new.dieying]
match <project> [--scope selected] [--reference auto] [--strength 65] [--output new.dieying]
suggest <project> [--assets 1,2,3] [--ratio 3:4] [--hero 2] [--pick all] [--output new.dieying]
export <project> <output-folder> [options]
```

- `inspect` 返回按序排列的素材尺寸、格式、可读性、拍摄信息及定位有无、作品和版式清单。`--details` 增加每格的调色及构图参数。两者均不输出 GPS 坐标、源文件名或标题正文。
- `proof` 生成每页最多 12 张的编号 JPEG 总览。`assets` 为原始素材，`pages` 为所有作品，含未勾选项。默认是 `pages`。总览会显示照片本身、作品中可见的文字和编号。
- `create` 逐个导入文件或按文件名自然排序读取文件夹首层的图片。每张图片生成一个单张作品。遇到导入错误时不保留半成品。
- `compose` 把方案应用到独立副本，源项目不改动。`create` 和 `compose` 目标都须是尚不存在的 `.dieying` 包。**项目包含全部原始素材，包括未使用的素材和定位数据。**
- `export` 生成新的成品文件夹。重名时追加序号。`--dry-run` 只读取和检查项目，不创建导出目录。正式导出时才会完整解码、编码并回读文件。

新命令成功时返回一行 JSON，进度和错误写入标准错误。请先检查进程退出状态，失败时退出码非零，个别预检错误也会在标准输出返回检查结果。`--help` 返回纯文本。结果中的项目名、本机路径和图片内容仍需妥善保管。

## 排版和局部修改

项目、素材和格子顺序以 `inspect` 为准。所有编号从 **1** 开始。方案为小于 4 MB 的 UTF-8 JSON 文件。可选 `name`，另选以下一种方式。

- [`pages`](../Examples/story.json) 按给定顺序生成一组作品。用 `cells` 指定素材建立新作品，或用 `page` 引用已有作品。引用时会保留原布局和格子，可以用 `slots` 局部修改。
- [`edits`](../Examples/adjust.json) 在副本内只修改指定作品，保留原来的顺序、选中状态和其他作品。每个条目必须有 `page`，同一页或同一格只能出现一次。

例如，以下方案保留其他作品，将第一张作品第一格的曝光设为 +0.15 EV，调整高光和橙色明度，并把该作品比例设为 3:4。

```json
{
  "edits": [
    {
      "page": 1,
      "ratio": "3:4",
      "slots": [
        {"slot": 1, "grade": {"ev": 0.15, "highlights": -25, "mix": {"橙": {"light": 5}}}}
      ]
    }
  ]
}
```

**参数均为目标值。** 省略的参数保持原值。指定 `look` 会先替换整套调色参数，再应用 `grade` 中的个别字段。`自动` 通过同一套亮度分析逐张计算。新格子未指定 `look` 时优先使用该素材在源项目中第一张单张作品的调色，否则使用原色。

| 字段 | 取值与含义 |
| --- | --- |
| `layout`、`cells` | 新作品默认「单张」。每个格子用 `asset` 指定素材序号，个数须和版式匹配。支持「上大下二」「一主三副」「九格」等，完整列表见 `inspect` |
| `page`、`slots` | 引用已有作品时省略 `layout` 和 `cells`。每个修改用 `slot` 指定格子序号，可带 `look`、`grade`、`placement` |
| `ratio` | 原片、3:4、1:1、9:16、4:5、4:3、16:9、3:2、2:3、2.35:1 |
| `selected` | 布尔值，控制默认导出范围 |
| `paper`、`split`、`margin`、`gap`、`corner` | 六位十六进制底色，不带井号。分割比例 0.2–0.8，外边距 0–16，间距 0–10，圆角 0–20 |
| `grade` | `ev` 在 −5 至 5 之间。高光 `highlights`、阴影 `shadows`、色温 `temperature` 等在 −100 至 100 之间。`mix` 支持红、橙、黄、绿、青、蓝、紫、粉的 `hue`、`saturation`、`light` |
| `placement` | `zoom` 为 1–8，`x`、`y` 为 −1 至 1，`turns` 为顺时针旋转的 90° 次数 0–3，`angle` 为 −45 至 45，`horizontal` 和 `vertical` 为 −100 至 100。`mirror` 和 `fit` 为布尔值 |
| `caption` | `title` 最多三行，`subtitle` 一行。`font` 可选宋体、黑体、粗黑、圆体、楷体、衬线。`align` 为左、中或右，`color` 为六位十六进制，`y` 为 0–100，`size` 为 1–24 |

## 导出选项

| 选项 | 说明 |
| --- | --- |
| `--scope selected` | 默认导出已勾选作品。可选 `all`、`current` 或 `3,1,2` 这样的不重复页码序列，按给定顺序输出 |
| `--metadata social` | 默认保留可用的拍摄参数，移除 GPS。`original` 可保留原定位，`clean` 移除拍摄参数和 GPS。拼图始终不带拍摄信息 |
| `--format jpeg` | 也支持 `heic` 和 `png` |
| `--edge 2880` | 长边 100–8192 像素。`0` 跟随单张原片长边，上限 8192，拼图为 4096 |
| `--quality 95` | 55–100 的整数，PNG 为无损编码 |
| `--p3` | 使用 Display P3，默认 sRGB |
| `--dry-run` | 输出计划、尺寸和 `audit`，不写文件 |

`audit.withCapture` 和 `audit.withGPS` 统计预计写入拍摄参数和定位的作品数。`audit.unreadable` 按本次输出顺序编号。`verified` 只在正式导出且全部回读通过后为真。原图中没有的拍摄信息不会补写。`original` 仍是重新渲染的成品，归档源文件请保留项目包。

## 旧命令

为兼容 1.0 的脚本，保留 `DieyingBatch <素材项目> <编辑项目> <目标> [长边|full|install]`。两个项目的素材清单必须完全相同。数字长边输出不带拍摄信息的逐张预览，`full` 按社交分享模式导出所选作品，`install` 复制完整工程。旧命令使用文本输出，新脚本推荐使用上面的 JSON 命令。

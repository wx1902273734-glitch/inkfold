<p align="center"><img src="docs/assets/icon.png" width="96" alt="Inkfold 图标"></p>

<h1 align="center">Inkfold</h1>

<p align="center">本地优先的 macOS Markdown 与 JSON 阅读编辑器。<br>左边是源码，右边是读得懂的文档。</p>

<p align="center">
  <a href="https://wx1902273734-glitch.github.io/inkfold/">落地页</a> ·
  <a href="https://github.com/wx1902273734-glitch/inkfold/releases/latest">下载 DMG</a> ·
  <a href="CHANGELOG.md">更新记录</a>
</p>

![Inkfold 对比视图](docs/assets/compare.jpg)

## 它能做什么

**Markdown**

- 编辑、分屏、阅读三种布局，大纲跳转，编辑区与预览区分别设置宽度和字体
- 在预览里直接选中文字改格式（加粗、斜体、删除线、代码、列表），左侧源码同步高亮，可撤销
- 表格按行列插入，预览中拖动表头调列宽和整表宽度
- 八种纸张背景（含两种夜读），导出自包含 HTML 和 A4 PDF

**JSON / JSON Lines**

打开 `.json`、`.geojson`、`.jsonl`、`.ndjson`，预览侧是一棵可折叠的结构树，并把字段内容转成可读形式：

| 原始内容 | 预览里看到的 |
| --- | --- |
| `"北京"` | 北京 |
| `"## 结论\n\n- **小雨**"` | 排好版的标题和列表 |
| 被转义两次的 `\\n` | 真正的换行，标注「已还原转义」 |
| 字符串里的 `{"model": …}` | 展开成子树 |
| `<present_files>{…}</present_files>` | 展开成内嵌结构 |
| 字段相同的对象数组 | 表格 |
| `"total_ms": 883087` | 883087 · 14 分 43 秒 |

另外：多个空字段收成一行；与兄弟字段重复的正文自动折叠；数组记录按名称和问题生成标题，列进大纲。解析失败时给出行、列和出错字符。顶栏可一键格式化（两格缩进，保留字段顺序和数字原文，中文不转义）。

**评测对比**

如果 JSON 里是「同一个问题、多个来源的回答」（例如多个模型的评测导出），预览顶部会出现对比视图：每题一行，每个来源一列，列头显示耗时，空回答和失败状态会标出来。识别依据是常见字段名：问题来自 `query_id` / `query` / `prompt`，来源来自 `model` / `site_name`，回答来自 `response_md` / `answer` / `output` 等。`Examples/eval-demo.json` 是一个可以直接打开的示例。

## 安装

1. 从 [Releases](https://github.com/wx1902273734-glitch/inkfold/releases/latest) 下载 `Inkfold-1.0.0-macOS.dmg`，把 Inkfold 拖进「应用程序」。
2. 适用于 Apple Silicon、macOS 14 或更新版本。
3. 安装包只做了本机临时签名，没有经过 Apple 公证。第一次打开时 macOS 会拦截：在「应用程序」里右键 Inkfold，选「打开」，再在弹窗里点「打开」。如果仍被拦截，到「系统设置 → 隐私与安全性」底部点「仍要打开」。

## 从源码构建

需要 Xcode 或 Command Line Tools（Swift 6）。

```bash
swift build
./scripts/check_core.sh          # 核心回归
swift run Inkfold                # 直接运行
./scripts/package_app.sh         # 生成 .build/Inkfold.app
zsh scripts/package_installer.sh # 生成 DMG
```

`Checks/PreviewRegression.swift` 是 WebKit / AppKit 交互回归，需要传入一份包含 11 张表格的 Markdown 文档，适合在本地有对应样本时运行。

## 边界

- Markdown 使用内置轻量解析器，未做 CommonMark / GFM 全量一致性认证；数学公式、Mermaid 尚未支持。
- JSON 预览只读，修改在源码侧进行。数组和 JSON Lines 预览最多显示 500 项。
- 「字段是不是 Markdown」「是不是评测导出」都是按经验规则判断，个别文件可能判断错，此时仍可看完整数据树。

## 设计

界面遵循 macOS 原生优先：系统工具栏分组、SF Symbols、原生文件与分享面板；只在内容呈现和阅读态编辑处自定义。方法见 [DESIGN.md](DESIGN.md)。

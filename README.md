# 本地电子阅读器（Local_Reader）

一款面向 Android 的离线电子阅读器，使用 Flutter 构建，支持 TXT、EPUB、PDF 三种主流格式。应用完全离线运行，不依赖任何在线书源。

当前版本：`v0.1.0`，最低支持 Android 7.0（API 24）。

## 下载安装

- Release 页面：<https://github.com/Wangchenglong-0712/Local_Reader/releases>
- 直接下载 APK：[ebook_reader-v0.1.0.apk](https://github.com/Wangchenglong-0712/Local_Reader/releases/download/v0.1.0/ebook_reader-v0.1.0.apk)

> 当前 release 构建使用默认调试签名，仅用于个人侧载安装，不用于应用商店分发。

## 功能特性

### 多格式离线阅读
- **TXT**：自动识别 UTF-8 / UTF-16 / GBK 编码；基于 `TextPainter` 懒分页，大文件按需排版。
- **EPUB**：内置 `epub.js` / `jszip` 资源，由本机回环 HTTP 服务提供，全程离线不访问外网。
- **PDF**：基于 `pdfx` 底层渲染 API 自绘页面，串行渲染队列 + LRU 缓存 + 前后页面预渲染。
- 支持字号、行距、背景主题（羊皮纸 / 护眼绿 / 夜间 / 纯黑）设置与记忆。

### 目录解析与章节导航
- 打开书籍后自动在后台扫描目录，工具栏「目录」打开层级章节列表，点击即可跳转。
- TXT：识别「第 X 卷/部/篇/章/回/节」、特殊章节（序言/楔子/番外等）、`Chapter N` / `Part N`、Markdown 标题，无强标题时回退到编号标题。
- EPUB：优先解析 EPUB3 `nav`，回退 EPUB2 `ncx`，保留层级。
- PDF：纯 Dart 解析 PDF 大纲，支持经典 xref、PDF 1.5+ 交叉引用流/对象流、命名目标、Action GoTo 及 UTF-16/GBK 标题；无内置大纲时按页生成兜底目录。

### 页面缩放
- 支持双指捏合与底部工具栏 `− / 百分比 / +` 按钮；点击百分比可重置为 100%。
- 缩放比例（80%–300%）全局持久保存，翻页、退出重开、重启应用后均保持，不自动重置。
- TXT / EPUB 按缩放后的字号重新排版并保持阅读位置锚点；PDF 页面放大后可拖动查看，翻页保持缩放与布局一致。

### 双页阅读与仿真翻页
- 横屏宽屏设备自动左右双页并排，竖屏或手机窄屏保持单页（TXT / PDF）。
- 仿真卷页翻页：拖动时纸张从右下角卷起并跟随手指，纸背显示当前页镜像内容，带卷曲明暗、折痕高光与投影；松手按拖动距离或速度决定翻页或回弹。
- 支持点击左右区域翻页、中间区域呼出菜单栏，以及左右方向滑动。

### 书架与阅读记录
- 自动扫描并导入本地书籍，书架展示阅读进度。
- 阅读进度与书签本地保存，重开自动恢复到上次位置。
- 书签列表支持跳转与删除。

## 开发与构建

### 环境要求
项目使用 conda 虚拟环境与本地化工具链，不改动系统全局环境变量。详细说明见 [ENV.txt](ENV.txt)。

- conda 环境：`ebook_reader`（`C:\miniconda3\envs\ebook_reader`，Python 3.11）
- Flutter / OpenJDK 17 / Android SDK：统一置于 `D:\ebook_reader_tools`（纯 ASCII 路径）
- 依赖清单见 [pubspec.yaml](pubspec.yaml)，完整锁定版本见 `pubspec.lock`

### 常用命令（在项目根目录 PowerShell 中执行）

```powershell
. .\scripts\env.ps1            # 注入本地工具链环境变量（仅当前会话）
flutter pub get                # 拉取 Dart 依赖
flutter analyze                # 静态检查
flutter test                   # 运行全部测试
flutter build apk --release    # 构建 release APK
```

构建产物输出：`build\app\outputs\flutter-apk\app-release.apk`

> 发布构建要求项目路径为纯 ASCII；当前工作区路径 `D:\Reader` 满足要求。

## 项目结构

```text
lib/
├── main.dart / app.dart          # 应用入口与依赖注入
├── core/                         # 主题、阅读配色、文本编码解码
├── data/                         # SQLite 数据库、书籍仓库/导入、数据模型
├── state/                        # 书架与阅读设置控制器（含缩放预览/提交）
└── features/
    ├── bookshelf/                # 书架页
    └── reader/
        ├── reader_page.dart      # 阅读页：目录/书签/缩放工具栏与进度保存
        ├── reader_layout.dart    # 宽屏双页判定
        ├── txt/                  # TXT 分页器与阅读视图
        ├── epub/                 # EPUB 本地服务与 WebView 阅读视图
        ├── pdf/                  # PDF 渲染缓存与阅读视图
        ├── toc/                  # TXT / EPUB / PDF 目录解析器
        └── widgets/              # 卷页容器、目录面板、书签/设置面板
assets/epub_reader/               # 离线 epub.js 与阅读模板
test/                             # 单元测试与 Widget 测试
scripts/env.ps1                   # 本地工具链环境脚本
```

## 测试

当前测试套件共 73 项，覆盖：

- TXT 分页、编码解码、书籍导入与仓库
- TXT 章节启发式解析、EPUB2 NCX / EPUB3 nav 解析、PDF 经典与 PDF 1.5 大纲解析及准确率统计
- 目录面板展示与章节跳转
- 缩放按钮/捏合、翻页保持缩放与排版、重置恢复、设置持久化
- 宽屏双页并排、单页模式、仿真卷页手势与拖拽回弹
- 翻页提交延迟（< 300ms）与多尺寸布局

运行：`flutter test`

## 说明

- 目录解析与页面渲染均为纯本地处理，不上传任何书籍内容。
- EPUB 手势与目录跳转由页面内 JS 与 Flutter 桥接协作完成；PDF 缩放时页面渲染分辨率会延迟更新以避免捏合过程中频繁重渲染。

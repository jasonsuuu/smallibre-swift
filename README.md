<div align="center">

# Smallibre Swift

A small, native macOS ebook manager in Swift — an enhanced derivative of [tajchert/smallibre](https://github.com/tajchert/smallibre).

macOS 14+ · Apple Silicon · GPL-3.0-only

[功能](#功能亮点) · [与上游的区别](#与上游-smallibre-的区别) · [构建](#从源码构建) · [致谢](#致谢)

</div>

**English:** Smallibre Swift is a lightweight, native macOS ebook manager written in Swift. It is a community-derived fork built on top of [tajchert/smallibre](https://github.com/tajchert/smallibre), keeping the small footprint and focused workflow of upstream while adding a Simplified Chinese interface, AI-assisted metadata filling (DeepSeek / OpenAI-compatible), custom cover editing, editable ISBN and publication date, library book deletion, and additional reliability hardening.

> 本仓库是基于 **[tajchert/smallibre](https://github.com/tajchert/smallibre)** 开发的 Swift 衍生版本。上游的作者与贡献者打下了整个项目的基础，完整署名与感谢见 [致谢](#致谢)。

**Smallibre 专注于电子书日常管理的核心需求：** 整洁的书库、实用的书籍信息、克制的 EPUB 个性化，以及可靠的阅读器传输。

![Smallibre 深色模式下的书库界面，展示四本虚构书籍与 Small Hours 详情面板](docs/screenshots/library.jpg)

<table>
  <tr>
    <td width="33%" align="center" valign="top"><a href="docs/screenshots/preview.jpg"><img src="docs/screenshots/preview.jpg" alt="预览 Small Hours 示例书的章节" width="100%"></a><br><b>章节预览</b></td>
    <td width="33%" align="center" valign="top"><a href="docs/screenshots/typography.jpg"><img src="docs/screenshots/typography.jpg" alt="为 Small Hours 设置衬线字体、行距与页边距" width="100%"></a><br><b>排版个性化</b></td>
    <td width="33%" align="center" valign="top"><a href="docs/screenshots/conversion.jpg"><img src="docs/screenshots/conversion.jpg" alt="为 Small Hours 准备的 Kindle AZW3 副本及转换说明" width="100%"></a><br><b>准备 Kindle 副本</b></td>
  </tr>
</table>

*截图沿用自上游项目，使用专门创作的虚构示例书书库拍摄；点击可查看大图。*

## 功能亮点

- **🪶 轻量原生。** 纯 Swift 编写，仅依赖 macOS 系统框架（SwiftUI、AppKit、WebKit、ImageIO、SQLite、zlib），没有第三方包依赖，也不需要额外运行时。
- **📚 本地书库。** 导入 EPUB、MOBI、AZW3；自动校验格式并按 SHA-256 去重，导入的原始文件与导出副本保持不可变。
- **✍️ 信息与整理。** 编辑标题、作者、语言、出版社、ISBN、出版日期、简介、标签、丛书与序号、已读状态；支持按系列排序、搜索、筛选、保存视图与批量编辑。
- **🎨 排版与预览。** 内置 WebKit 预览，可调整字体、衬线、字号、行距、页边距等 EPUB 排版。
- **📖 阅读器传输。** 自动识别已挂载的 Kindle，支持发送 AZW3、浏览、下载、备份与删除所选副本。
- **🇨🇳 简体中文界面。** 完整的中文界面，可在设置中随时切换语言与外观。
- **🤖 AI Fill。** 可选接入 DeepSeek 或任意 OpenAI 兼容端点，根据表单内容补全书目信息，绝不读取或上传书籍正文。

### 在上下游基础上新增或增强

- **AI Fill 元数据补全**：默认使用 DeepSeek（`https://api.deepseek.com`，`deepseek-chat`），也可配置任意 OpenAI 兼容的 Chat Completions 端点。API Key 保存在 macOS 钥匙串中；支持「填充空字段」与「替换全部字段」，AI 建议只填入表单，点击 **保存修改** 才会写入。仅 DeepSeek 端点会启用服务端联网搜索来核对 ISBN，书籍正文永远不会被上传。详见 [AI Fill 与隐私](#ai-fill-与隐私)。
- **自定义封面**：可更换书库封面，并在书库、EPUB 导出以及 EPUB → AZW3 转换中使用；**恢复原始封面** 可退回内嵌封面或自动生成的封面。
- **更完整的元数据编辑**：可编辑 ISBN（`dc:identifier`）与出版日期（`dc:date`），并写入准备好的 EPUB 副本；原始导入文件不会被修改。
- **删除图书**：在右键菜单或「图书」菜单中删除所选图书（⌘⌫），确认后仅移除书库记录、Smallibre 存储的副本与封面文件，不会触碰库外原文件、阅读器副本或备份。
- **简体中文界面与设置**：新增语言（跟随系统 / English / 简体中文）与外观（跟随系统 / 浅色 / 深色）设置，并覆盖应用的主要界面；极少数来自核心层的动态错误文本仍可能显示英文。
- **稳定性与安全加固**：加强 ZIP 中央目录的重复条目与重叠检测、设备文件的相对描述符有界读取与符号链接拒绝、备份目录逃逸校验、转换产物清单校验、Open Library 查询的限速与缓存改进等。
- **版本号**：当前应用版本为 **0.5.1**（`Resources/Info.plist`）。

## 与上游 Smallibre 的区别

| 功能 | 上游 Smallibre | 本仓库（Smallibre Swift） |
| --- | --- | --- |
| 界面语言 | 英文 | 英文 + 简体中文 |
| AI 补全信息 | 无 | AI Fill（DeepSeek 默认，兼容 OpenAI 接口） |
| 封面 | 仅读取内嵌封面 | 支持自定义封面并用于 EPUB 导出与 Kindle 转换 |
| 元数据编辑 | 标题、作者、语言、出版社、简介、标签、丛书、已读状态 | 另可编辑 ISBN 与出版日期 |
| 删除图书 | 无 | 支持单个/批量删除（带确认） |
| 设置面板 | 无 | 语言、外观与 AI Fill 配置 |
| 其他 | — | ZIP 校验、设备读取、备份路径、转换产物校验等加固 |

其余核心流程与上游一致：本地导入、EPUB 预览与排版、EPUB → AZW3 转换、已挂载 Kindle 的传输与管理。

## 系统要求与安装

- macOS 14 或更高版本
- Apple Silicon（当前构建面向本机架构；未提供通用二进制）
- 从源码构建需要安装带 Swift 6 的 Xcode 工具链

本仓库目前不提供预编译安装包，请从源码构建后运行。上游项目的 [GitHub Releases](https://github.com/tajchert/smallibre/releases) 与 Homebrew tap 由上游维护，不包含本仓库的修改。

**首次打开：** 构建出的应用仅做本机临时签名（ad-hoc），未经过公证。若 macOS 阻止打开，请前往 **系统设置 → 隐私与安全性 → 仍要打开**（参考 [Apple 的说明](https://support.apple.com/en-us/102445)）。

## 从源码构建

需要 macOS 14+ 与 Swift 6 Xcode 工具链。在仓库根目录执行：

```sh
swift test
bash scripts/build-app.sh
open build/Smallibre.app
```

也可用 Xcode 直接打开 `Package.swift`。`scripts/build-app.sh` 会生成 `build/Smallibre.app`（包含阅读器辅助进程、图标、许可证与示例书）并做本机临时签名，可用下面的命令校验签名：

```sh
codesign --verify --strict build/Smallibre.app
```

调试时可使用独立的一次性书库，避免污染真实数据：

```sh
build/Smallibre.app/Contents/MacOS/Smallibre --library /tmp/smallibre-dev-library
```

可选参数 `--import /绝对路径/book.epub` 会在启动时导入指定文件。默认数据目录为 `~/Library/Application Support/Smallibre/`。

## 使用指南

### 你的第一本书

1. 打开 Smallibre，选择 **用示例书体验**，或直接拖入你自己的电子书。
2. 选中一本书即可预览，或打开 **详情与排版…**。
3. 连接已挂载的 Kindle 并选择 **发送到 Kindle**，或按 **⌘E** 导出文件。

### 整理书库

在 **详情与排版…** 中可编辑标题、作者、语言、出版社、ISBN、出版日期和简介；添加用分号分隔的标签、丛书及可选序号，并标记已读或未读。整理字段只保存在本地书库中；导出时 EPUB 保留书中内嵌的整理元数据。

- **自定义封面**：点击 **更换封面…** 选择图片，它会用于书库显示、导出的 EPUB 副本与 Kindle 转换；**恢复原始封面** 可还原为内嵌封面或自动生成的封面。
- **批量编辑**：使用 **列表显示** 进行多选（或 ⌘ 点击 / ⇧ 点击封面），选择 **编辑所选详情…**（⌘I）修改作者、出版社、语言、标签、丛书或已读状态。只有勾选的字段会变化，失败时整批保持不变。
- **删除图书**：右键选择 **删除图书…** / **删除所选图书…**，或使用「图书」菜单与 ⌘⌫。确认后仅删除书库记录、自定义封面和 Smallibre 存储的副本；库外的原文件、Kindle 副本和备份不受影响。
- **搜索与保存视图**：搜索会匹配标题、作者、出版社、简介、ISBN、标签与丛书，可再结合 **筛选** 与格式；选择 **保存视图…** 可将其固定到侧边栏，随书库变化自动更新。

### AI Fill 与隐私

在编辑面板中选择 **AI Fill**：

- **填充空字段** — 只补充空着的字段；已有文字的字段不会被覆盖，并在提示中列出被保留的字段（包括简介）。
- **替换全部字段** — 用 AI 建议覆盖全部字段，包括丛书与丛书序号。

首次使用前请打开 **设置**（侧边栏左下角的齿轮按钮），在 AI Fill 区域填写 API 地址、模型与 API Key：

- 默认地址为 `https://api.deepseek.com`，默认模型为 `deepseek-chat`；可在 [platform.deepseek.com](https://platform.deepseek.com) 申请 Key。
- 也可改用其他 OpenAI 兼容端点与模型；远程端点必须填写 Key，`localhost` 模型可免 Key。
- API Key 仅保存在 macOS 钥匙串中，不写入书库数据库。

隐私边界：

- 只有编辑表单中已有的书籍信息（标题、作者、语言、出版社、ISBN、出版日期、简介、标签、丛书、序号）与文件名会被发送，**书籍正文永远不会上传**。
- 对 DeepSeek 端点，AI Fill 会启用服务端的联网搜索来核实 ISBN；搜索内容仅限表单中已有的书籍信息。其他 OpenAI 兼容端点不会收到该工具。
- AI 建议只填入表单，不会自动保存；请检查后点击 **保存修改**。
- AI 提议的 ISBN 只有在是完整的 ISBN-10 或 ISBN-13 且校验位有效时才会被接受，否则会被忽略；常见的错误（例如给有效 ISBN-10 直接加 978 前缀）会被修正。

### 发送到阅读器与导出

Smallibre 会自动识别已挂载的 Kindle，也可通过文件夹选择器手动指定挂载目录。发送或修改设备元数据前会先备份并校验；没有自动镜像。若传输被中断，请查看 **备份与历史** 并刷新阅读器后再重试——取消并不代表没有写入任何内容。

**转换面向普通的可重排书籍。** 复杂版式、SVG/MathML、脚本与媒体叠加不受支持，自定义字体会回退到阅读器字体；请阅读 [转换限制](docs/epub-kindle-limitations.md) 并在阅读器上确认结果。

### 阅读器兼容性

**阅读器需要以挂载磁盘或文件夹的形式出现在 Mac 上。** 挂载流程已在 Kindle Paperwhite（第 11 代）上验证，其他型号仍待覆盖。

| 书籍或连接 | 当前支持情况 |
| --- | --- |
| 可重排 EPUB | 导入、预览、编辑元数据与排版、导出 EPUB |
| 受支持的 EPUB → Kindle AZW3 | 原生转换、转换说明、本地导出、发送到已挂载 Kindle |
| 无 DRM 的 MOBI / 独立 AZW3 | 导入并原样导出原始字节；在受支持的设备副本上更新元数据 |
| 已挂载的 USB 阅读器 | 浏览、传输、下载、备份与删除所选副本 |
| MTP 阅读器 | 尚无应用内连接与传输 |
| 受 DRM 保护的书 / KFX | 仅限有限的设备列表；不支持解密、导入或编辑 |

### 快捷键

| 快捷键 | 功能 |
| --- | --- |
| ⌘O | 添加图书 |
| ⌘K / ⌘F | 搜索全部图书 / 当前集合 |
| ⌘R | 预览所选 EPUB |
| ⌘I | 编辑所选图书详情（支持多选） |
| ⌘E | 导出文件 |
| ⌘⌫ | 从书库删除所选图书（需确认） |
| ⇧⌘F | 在访达中显示原文件 |
| ⇧⌘R | 刷新阅读器 |
| ⌘1–⌘6 | 切换书库集合与阅读器视图 |

单本图书相关命令需要恰好选中一本；⌘I 支持多选；应用的原生菜单列出了全部快捷键。

## 已知限制

- 应用为临时签名且未公证；构建产物仅面向本机架构，不提供通用二进制。
- 不支持 DRM 书籍与 KFX 解密；不解析 ZIP64；单书/归档上限 256 MB、单资源 64 MB、XML 8 MB、ZIP 条目 10,000 条。
- 尚未支持 MTP 阅读器连接与传输。
- 自定义封面用于书库展示、EPUB 导出与 EPUB → AZW3 转换；MOBI/AZW3 的原样导出仍保留原始字节。
- 简体中文翻译覆盖主要界面与提示，少量动态错误或回执文本可能保留英文。
- 批量元数据编辑、AI Fill 等修改只作用于书库副本或新导出的文件，不会改写导入的原文件。

## 项目结构

| 位置 | 职责 |
| --- | --- |
| `Sources/SmallibreApp` | SwiftUI 界面、AppKit 面板与 WebKit 预览；`Theme.swift`、`Components.swift` 为设计系统；`Localization*.swift` 为界面本地化 |
| `Sources/SmallibreCore` | 书籍解析、受限 ZIP 处理、EPUB 编辑、SQLite 书库、元数据查询、AI 元数据建议、设备操作与备份 |
| `Sources/SmallibreReaderHelper` | 独立可执行文件，承担可能阻塞的已挂载设备 I/O，经 JSON 与主应用通信 |
| `Sources/CSQLite`、`Sources/CZlib` | 系统库模块映射，无下载的第三方包 |
| `Tests/SmallibreCoreTests`、`Tests/SmallibreAppTests` | 核心与界面的回归测试及自建测试夹具 |
| `scripts/build-app.sh`、`Resources/Info.plist` | 发布包组装、辅助进程、图标生成与版本信息 |

更详细的开发约定与不变量见 [AGENTS.md](AGENTS.md)；上游技术文档位于 [docs/architecture/](docs/architecture/)，包括 [EPUB 到 Kindle 工作流](docs/architecture/epub-kindle-workflow.md)、[阅读器可靠性](docs/architecture/reader-reliability.md) 与 [MTP 现状](docs/handoffs/mtp-readers.md)。

## 贡献

欢迎提交缺陷报告、兼容性反馈与聚焦的修复，请先阅读 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [AGENTS.md](AGENTS.md)。安全问题的报告方式见 [SECURITY.md](SECURITY.md)，请勿在公开 issue 中附带密钥、私人书籍或可用的漏洞利用细节。

## 致谢

- **[tajchert/smallibre](https://github.com/tajchert/smallibre)** — 本项目的基础与源头，感谢上游作者及所有贡献者。本仓库的架构、SwiftUI 界面、核心引擎、测试、文档、界面截图以及 "Small Hours" 示例书与测试夹具均来自或基于上游项目；没有上游的工作就没有这个版本。
- **[Calibre](https://calibre-ebook.com/)** — 电子书管理领域的标杆与灵感来源。本项目未捆绑任何 Calibre 代码，Calibre 是独立的 GPL-3.0 项目。
- **[DeepSeek](https://platform.deepseek.com)** — AI Fill 的默认服务提供方；AI Fill 为可选功能，也可改用其他 OpenAI 兼容端点，与本仓库无隶属或背书关系。
- **[Open Library](https://openlibrary.org)** — 书籍元数据查询来源，查询为显式、有限速与缓存。
- **Apple 系统框架与开源组件** — SwiftUI、AppKit、WebKit、ImageIO、Keychain、SQLite 与 zlib。

## 许可证

本项目遵循 **[GPL-3.0-only](LICENSE)**，与上游 [tajchert/smallibre](https://github.com/tajchert/smallibre) 一致。作为衍生作品，本仓库同样以 GPL-3.0-only 发布；再分发时请保留许可证与上游署名。项目不包含 Calibre 代码；内置的 "Small Hours" 示例书与测试夹具由上游项目为本项目创作。

<div align=center>

<h1>Kazumi Plus</h1>

<img src="assets/images/logo/logo_rounded.png" width=200></img>

<img src="https://img.shields.io/badge/Flutter-03A9F4?style=for-the-badge&logo=flutter&logoColor=white"></img>
<img src="https://img.shields.io/badge/Dart-00B4AB?style=for-the-badge&logo=Dart&logoColor=white"></img>
<img src="https://img.shields.io/badge/License-GPL--3.0-blue?style=for-the-badge"></img>

<p>基于 <a href="https://github.com/AzlmZ-del/Kazumi-Plus">AzlmZ-del/Kazumi-Plus</a> 的个人ai魔改版番剧采集与在线观看程序。</p>
</div>

> **这不是官方项目。** 与上游作者、官方仓库无关，也**没有向上游提 PR 的打算**。
> 改动全部由个人需求驱动，按自己手头的源和用法维护，不承诺功能通用性。
>
> **AI 修改声明：** 本仓库相对基准提交 `6e7f4ef` 自有的魔改、小修复与文档**由 AI（DeepSeek Harness）完成**。人类仅提出需求、测试验收和执行发布。

## 这是什么

上游 [Predidit/Kazumi](https://github.com/Predidit/Kazumi/) 是使用 Flutter 开发的番剧采集与在线观看程序，
支持基于 XPath 的网页规则和基于 JSON API 的规则，以及播放器、弹幕、Anime4K 超分、追番、
时间表、下载、跨设备同步、DLNA 投屏和 Syncplay 一起看等功能。
这个仓库在上游基础上根据个人需求增加了 Lanerc 规则适配、默认规则直达播放和 WebDAV 同步偏好等改动。

应用显示名是 **Kazumi Plus**。Android 的 `applicationId` 为 `com.patch.kazumi`，
与官方版 `com.predidit.kazumi` 不冲突，**Android 上可以与官方版同时安装**。

配套的规则仓库在 [**AzlmZ-del/Kazumi-Plus-Rules**](https://github.com/AzlmZ-del/Kazumi-Plus-Rules)/[**Xiaoye-228/personal-rule**](https://github.com/Xiaoye-228/personal-rule)。

## 主要改动

以下按当前源码说明，部分改动可能尚未包含在最新安装包中，已发布内容请以对应 Release 的说明为准。

| 功能 | 说明 |
|---|---|
| **多规则仓库** | 可同时挂多个第三方仓库，规则条目记录来源；目录聚合、同名去重、按仓库地址路由下载，另有独立管理页 |
| **内置个人仓库** | 官方仓库与 `AzlmZ-del/Kazumi-Plus-Rules` 均内置，可关闭、不可删除；首次使用默认只启用个人仓库，官方仓库可手动开启 |
| **网络加速** | Bangumi 接口与图片各自选择直连 / ECH / 镜像；规则仓库选择 GitHub 直连或镜像，提供 gh-proxy、ghfast、jsDelivr、GitCode 等选项和延迟检测 |
| **规则登录与播放接口** | 规则可声明登录流程，本地保存凭据并缓存、复用登录令牌；可通过播放接口解析视频直链 |
| **详情页增强** | 剧集页签、已播出/未播出区分、剧集简介内联展开、独立剧集讨论页和内部浏览器 |
| **Bangumi** | R18 条目搜索、无中文名条目可选保留；部分评论请求在镜像失败时回退官方 ECH 通道，有权限要求的内容仍需有效账号授权 |
| **时间表增强** | 按放送时刻分组，显示平台档期与剧集标签；平台链接可在内部浏览器或系统浏览器中打开 |
| **下载增强** | 支持 fMP4 HLS、独立音轨、初始化分片与字节范围；保留下载线路选择、从已有记录继续添加剧集；Android 可将本地 MPEG-TS HLS 重封装为 MP4 并保留弹幕缓存，fMP4 或独立音轨下载保留 HLS 播放 |
| **默认规则与播放来源** | 规则管理可设置默认规则和「记住播放来源」开关；开启时开始观看按记忆或默认规则自动选源，关闭时直接打开原版来源选择；播放页可从选集面板重新选择来源 |
| **我的与观看统计** | 全新「我的」页：近 7 天观看柱状图与快捷磁贴；横屏使用宽版、竖屏使用紧凑版；顶部「设置」统一进入其余设置 |
| **超分辨率** | 新增 Anime4K「仅锐化」档位，使用 S 模型修复画面但不放大分辨率；保留原有效率档与质量档 |
| **音量平衡（实验性功能）** | 实时动态均衡整条音轨的响度，安静处适当提高、响亮处适当降低；默认关闭，Windows x64 与 Android arm64 可用，Android 与「低延迟音频」互斥 |
| **同步与备份** | 扩展 Bangumi Token / 网页会话登录与追番冲突处理；WebDAV 兼容多个 `WWW-Authenticate` 认证挑战，可选同步历史、收藏、弹幕屏蔽词及备份账号信息，支持本机 / 云端 / 最近更新冲突偏好，另有本地备份与恢复 |
| **独立 Android 包名** | Android 上与官方版并存安装 |
| **Lanerc专用适配** | 本 fork 内置对应协议适配（详见下方 AI 魔改与修复明细） |

规则仓库的镜像改写只作用于两个内置仓库，第三方仓库按其配置地址访问。
GitCode 只镜像官方仓库，个人仓库在该选项下回退到 gh-proxy。

## 规则与兼容性

当前上游也支持 JSON API 规则与验证码配置。搜索和章节可分别选择 XPath / API，
也可混合使用；API 模式本身不要求使用本版。以下区分上游共有字段与本版扩展：

| 字段 | 用途 | 兼容性 |
|---|---|---|
| `searchMode` / `chapterMode` | 分别选择 `xpath` 或 `api` | 当前上游已支持 |
| `searchApiConfig` / `chapterApiConfig` | API 请求与响应字段映射 | 当前上游已支持 |
| `chapterApiConfig.episodePage` | 生成剧集播放页 URL 的模板 | 当前上游已支持 |
| `antiCrawlerConfig` | XPath 搜索的验证码配置 | 当前上游已支持 |
| `auth` | 登录请求、`tokenPath` 与令牌请求头 | 本版扩展 |
| `chapterApiConfig.play` | 将剧集入口解析为媒体直链的 API 配置 | 本版扩展 |

依赖 `auth` 或 `chapterApiConfig.play` 的规则需要本版；当前上游会忽略这些扩展，
重新保存或导出时也不会保留。配置 `play` 后会跳过 WebView，接口解析失败时不会自动回退到 WebView。
规则文件只描述登录流程，账号密码由用户在客户端填写。

## AI 魔改与修复明细

本 fork 在基准提交 `6e7f4ef` 之上自行开发的改动均由 AI 完成，主要包括：

### 1. Lanerc客户端内置适配

本 fork 内置对应协议适配。规则 JSON 中声明 `lanercConfig.enabled = true` 时会启用
`LanercRuleEngine`；**配套的规则文件不随本仓库上传**，需要自行准备并导入。
协议说明与边界见 [`docs/LANERC.md`](docs/LANERC.md)。

- DoH TXT 节点自动发现、缓存和回退节点；可选 `lanercConfig.apiHost` 固定 API 根地址。
- 加密搜索接口与 v2 详情接口：置换 Base64 字母表与 AES-256-ECB 解密，线路与剧集映射。
- 搜索标题精确匹配优先：忽略空格、大小写和常见标点；存在精确标题时过滤仅共享关键词的近似条目，没有精确命中的部分关键词仍保留原模糊搜索结果。
- 播放接口 `app/v2/play`：解析 protobuf 并做 AES-256-GCM 解密；对广告样式路径嗅探视频魔数，避免误过滤伪装成 PNG 的 MP4。
- 可选账号登录：密码按协议要求提交小写 MD5，登录令牌按原样发送；另外支持游客验证码作为后备。
- 弹幕接口：按作品与集数获取弹幕，并转换颜色、时间及滚动/顶部/底部类型；无数据或失败时才回退原有弹弹play 流程。
- 规则编辑器、规则账号页与本地凭据存储增加 `lanercConfig`、账号及游客凭据支持。

### 2. 规则仓库界面修复

- 修复已安装条目的「已安装」状态被裁剪成三个小白点的问题。原因是 `RuleCard` 底部操作行固定为 32px，而该状态又额外设置了上下各 14px 的 padding，文本高度只剩 4px；现已去掉垂直 padding，并新增 widget 回归测试。

### 3. 默认规则与播放来源

- 规则管理可为已安装规则设置或取消「默认规则」；删除或重命名规则时同步清理或迁移默认项与相关记忆。
- 规则管理新增「记住播放来源」开关，默认开启。关闭后「开始观看」直接打开完整来源选择面板，不使用默认规则直达或旧记忆、不显示「已记住」标记，也不会写入新选择。已保存的默认规则和来源记忆不清除，重新开启后继续使用；选集面板的「播放来源」入口始终保留。
- 点击「开始观看」时优先使用该番剧记住的规则与搜索结果；没有记忆时使用默认规则搜索。仅有 1 条且名称完全匹配时自动播放；2 条及以上弹出 Material 3 单选弹窗；无结果、失败或需要验证时回退完整来源选择页。
- 弹窗或来源选择页明确选中并成功取得剧集列表后，会按番剧记住所选规则与搜索结果；来源选择页可随时改选并覆盖记忆，已记住的结果带书签标记。单番剧记忆优先于全局默认规则。
- 选集面板的「播放线路」上方新增「播放来源」入口，可直接切换规则与搜索结果；切换时优先保留当前集数，新来源没有该集时从第一集开始。

### 4. WebDAV 同步偏好

- 「设置 → 同步设置 → 多设备同步」新增可展开的「同步偏好」卡片，提供「以本机为准」「以云端为准」「保留最近更新」三档冲突策略，并作用于观看记录、收藏列表与弹幕屏蔽词三类数据。
- 偏好只裁决同一对象的冲突（包括一边删除、一边仍有数据），仅一边存在的数据仍会双向合并；用户凭据继续由独立的备份 / 恢复按钮控制。默认「保留最近更新」，保持原有行为。
- 裁决结果会以新的同步版本写回，避免其他设备的旧版本在下一次同步时覆盖选择；卡内同时提供「同步结果提示」开关，用于控制手动同步的开始与成功提示，失败提示始终保留。

### 5. 弹幕加载控制

- 弹幕设置的「弹幕来源」新增「规则弹幕」开关，默认开启。关闭后直接跳过 Lanerc 规则自带弹幕的请求与解析，不改动弹弹play 等回退来源，也不影响手动检索弹幕。
- 规则弹幕拥有独立的显示开关；关闭「弹弹play」不会再连带隐藏规则弹幕。
- 新增「弹幕加载失败提示」开关，默认开启。关闭后不再弹出自动加载失败的「弹幕加载失败，可手动检索」提示；失败日志和手动检索入口仍保留。

### 6. 构建与测试补充

- 新增对应协议、规则引擎、凭据存储、请求字节返回及已安装标签的回归测试；实时网络测试通过 `LANERC_LIVE=1` 等环境变量按需启用。
- 新增默认规则、番剧级来源记忆、结果选择弹窗、播放页来源切换、WebDAV 冲突偏好与同步结果提示，以及播放来源记忆开关、规则弹幕与加载失败提示开关等自动化测试。
- Windows CMake 中 MSVC 的 `/wd"4100"` 写法改为 `/wd4100`，兼容部分 CMake/Ninja 工具链。

### 7. 2.7.0 上游同步

`2.7.0` 选择性同步了原版 [Predidit/Kazumi](https://github.com/Predidit/Kazumi) 截至 `0d278d6` 的功能更新，相关提交保留原作者与 cherry-pick 来源；上游自己的 `version 2.5.1` 纯版本号提交未套用，版本号由本 fork 统一管理。

- **下载**：支持带独立音轨与字节范围的 fMP4 HLS、`EXT-X-MAP` 初始化分片，以及显式/隐式字节范围；续传会校验分段长度并保留嵌套播放列表的严格失败语义。Android 原有 Media3 重封装仅接受 MPEG-TS，因此 fMP4/独立音轨下载会保留为 HLS 播放，不自动转 MP4；原有 TS 自动转换行为不变。
- **WebDAV**：处理多个 `WWW-Authenticate` 响应头，优先选择客户端支持的 Digest/Basic 认证挑战，修复部分服务认证失败。
- **播放器**：新增超分辨率「仅锐化」模式；为 libmpv 配置 GPU shader 缓存目录，并处理 MSIX 下缓存路径的物理目录映射。
- **「我的」页与依赖**：移植近 7 天观看统计与横竖屏自适应布局，保留本 fork 的「关于软件」文案、按钮样式钩子与网络设置路由；新紧凑页的其余设置统一从右上角「设置」进入。Flutter 最低版本升至 `3.50.4`，`webkit_webview` 升至 `0.1.2`，media-kit 升至 `733f5d6`（含 Darwin libmpv 0.7.0 与 Linux libmpv 新二进制）。
- **回归测试**：新增 fMP4 下载、WebDAV 多认证头、仅锐化模式、Android 重封装保护及「我的」页统计与布局测试。`2.7.0` 发布前完整测试 1750 项通过、6 项跳过，静态检查无 error / warning。

### 8. 2.7.1 音量平衡（实验性功能）

- 播放设置和播放器菜单新增「音量平衡（实验性功能）」开关，默认关闭。开启后对整条音轨实时调平：安静片段适度提高、响亮片段适度降低；不是人声分离，可能带来泵动或底噪抬升。当前随包本地库只支持 Windows x64 和 Android arm64。
- 启用时的音频滤镜链为 `lavfi=[dynaudnorm=f=100:g=7:p=0.89:m=5:r=0.18],scaletempo2=max-speed=8`；关闭时恢复原 `scaletempo2=max-speed=8`。
- **Android 与「低延迟音频」互斥。** 低延迟音频默认开启，此时音量平衡开关置灰不可操作；先手动关闭低延迟音频后，才能开启音量平衡。音量平衡开启后，低延迟音频自动保持关闭且开关置灰；关闭音量平衡后，低延迟音频恢复可选。两者的说明文字都会提示冲突。旧版本若曾同时保存两项为开启，以低延迟音频为准，设置页会显示音量平衡为关闭，并在关闭低延迟时清除失效的音量平衡偏好。
- Windows x64 的 `libmpv-2.dll` 换成上游完整构建（`v0.42.0-269-gafd386480`，含 `dynaudnorm`）；Android arm64 使用在 Predidit 的构建脚本中增加 `--enable-filter=dynaudnorm` 后重建的 `libmpv.so`。相关来源、哈希与许可见下方「开源组件与许可」。
- 新增音量平衡定向测试 5 项（配置、持久化、开关和 Android 互斥规则）；完整测试 1755 项通过、6 项跳过，静态检查无 error / warning。Windows x64 与 Android arm64 已由仓库所有者试听确认增益明显。

### 9. 2.7.2 上游同步

`2.7.2` 选择性同步了原版 [Predidit/Kazumi](https://github.com/Predidit/Kazumi) 截至 `6e894be` 的 12 个功能提交（`6e894be` 本身只是把上游版本号改为 `2.5.2`，按本 fork 的版本管理约定未套用），并保留原作者与 cherry-pick 来源。

- **规则页重设计**：规则仓库改为按「可更新 / 未安装 / 已安装」分组并增加大标题栏与搜索；新增规则详情面板，支持在列表页从详情直接更新、测试、编辑、分享或删除；规则编辑器改用分组表单与分区导航；保留本 fork 的多规则仓库、来源标记与同名来源查看、默认规则和「记住播放来源」开关、Lanerc 登录配置与规则账号入口、仅直连声明，以及旧测试页的线路/剧集逐级验证与试播放能力。
- **搜索页重设计**：新的搜索筛选面板、排序菜单、搜索历史与关键词/日期/评分等实时筛选；保留 R18 内容即时过滤与刷新、Bangumi 授权错误提示与账号入口、已收藏结果高亮，以及自定义日期按包含结束日保存、往返不漂移的处理。
- **统一设置与外观**：多数设置页迁移到新的 `SettingsListPage`、分组行与统一确认弹窗；新增配色方案选择页（`/settings/theme/color`）与主题色逻辑重构；保留本 fork 新增的下载并发设置、下载缓存与线路相关选项、界面设置、弹幕规则来源与未加载提示、音量平衡与低延迟音频互斥、应用标题「Kazumi Plus」及全局 Toast 宿主。
- **其它调整**：同步宽屏标题层级、热门页标题对齐、pane 圆角、定时关闭的响应式状态与搜索键盘处理；保留本 fork 现有的下载（Android MP4 重封装、添加集数、下载线路选择、fMP4/独立音轨）、WebDAV/Bangumi 同步与备份页面及时间表页面实现。
- **验证**：完整测试 1755 项通过、6 项跳过；静态检查 0 error / 0 warning。版本为 `2.7.2+20702`。

以上自有改动由 AI 编写；上游移植部分的作者与提交来源以 Git 历史为准。仓库所有者的角色是提出需求、测试验收与执行发布。

## 安装

从本仓库的 [Releases](https://github.com/Xiaoye-228/Kazumi-Plus/releases) 下载，按设备选择：

| 平台 | 安装包 | 使用方式 |
|---|---|---|
| Android | **arm64-v8a APK** | 下载后安装；不提供其他 Android 架构的发布包 |
| Windows x64 | **EXE / ZIP** | EXE 安装使用；ZIP 需完整解压后运行 `KazumiPlus.exe`，保留同目录的依赖与资源 |

**设置 → 关于 → 检查更新** 读取本仓库的最新 Release，可下载安装包。
Android 会调用系统安装器，EXE 安装器没有代码签名证书，因此 Windows SmartScreen 可能提示未知发布者，不影响安装；ZIP 需退出应用后手动解压替换。
其他平台保留上游的构建配置，需自行构建，兼容性以实际构建与运行结果为准。

## 构建

当前配置要求 **Flutter `>=3.50.4`**、Dart `>=3.10.0 <4.0.0`；可使用 Flutter 3.50.4
及其自带的 Dart。工具链准备见 [Flutter 官方文档](https://docs.flutter.dev/get-started/install)。
依赖还包含 GitHub 与原生构建资源，构建时需要相应的网络访问能力。

- Android：准备 Android SDK、JDK（Android 发布工作流使用 JDK 21），当前固定 NDK 为 `28.2.13676358`。
- Windows：在 Windows 上准备 Visual Studio 的“使用 C++ 的桌面开发”工作负载及 Windows SDK。

Windows x64 如需启用实验性音量平衡，还要将上游完整 libmpv 的 `libmpv-2.dll` 放到 `native/windows_x64/`。
该文件约 118 MiB，超过 GitHub 普通 Git 的单文件 100 MiB 限制，所以源码仓库不提交它（本地构建和发布 ZIP / EXE 中包含）。
可从 [shinchiro/mpv-winbuild-cmake 的 20261210 版本](https://github.com/shinchiro/mpv-winbuild-cmake/releases/tag/20261210) 下载
`mpv-dev-x86_64-20261210-git-afd386480c.7z`，解压出 `libmpv-2.dll`；其 SHA-256 应为
`0cdea144d82472c0fa7b74e6184d30cbea123d2bcad9f4f8dec9bded4fccb62a`。Android arm64 所需的带 `dynaudnorm` 的
`libmpv.so` 已放在 `native/android_arm64/`。缺失 Windows 完整库时会回退到上游精简库，音量平衡在 Windows 上不可用。

弹弹play 与 Bangumi 镜像接口的签名凭据通过以下四个 `--dart-define` 注入；
凭据读取代码使用 `String.fromEnvironment`，默认值为空。未提供凭据时，相关接口可能不可用。
Flutter 不会自动加载 `.env`；本机私有构建脚本未纳入版本库，公开构建请使用 Flutter 命令。

先在仓库根目录获取依赖：

```bash
flutter pub get
```

Android arm64 示例（以下为 Bash 的续行语法，将占位值换成自己的凭据）：

```bash
flutter build apk --release --split-per-abi --target-platform android-arm64 \
  --dart-define=DANDANAPI_APPID=YOUR_DANDAN_APPID \
  --dart-define=DANDANAPI_KEY=YOUR_DANDAN_KEY \
  --dart-define=KAZUMI_APPID=YOUR_MIRROR_APPID \
  --dart-define=KAZUMI_KEY=YOUR_MIRROR_KEY
```

产物为 `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`。
Android 签名从本地 `android/key.properties` 读取，文件中的 `storeFile` 相对 `android/` 目录解析。
未配置时会使用 debug 密钥，即使指定 `--release` 也无法覆盖使用发布密钥签名的版本。

Windows x64 示例（PowerShell）：

```powershell
flutter build windows --release `
  --dart-define=DANDANAPI_APPID=YOUR_DANDAN_APPID `
  --dart-define=DANDANAPI_KEY=YOUR_DANDAN_KEY `
  --dart-define=KAZUMI_APPID=YOUR_MIRROR_APPID `
  --dart-define=KAZUMI_KEY=YOUR_MIRROR_KEY
```

产物位于 `build/windows/x64/runner/Release/`，分发时需保留整个目录。
如需生成 MSIX，可在 Windows 构建完成后运行 `dart run msix:create`；当前配置不自动签名，
生成可安装、可覆盖升级的 MSIX 还需配置相应的签名证书。

## 开源组件与许可

本项目自身代码基于 **GNU GPL v3.0** 授权，完整文本见 [`LICENSE`](LICENSE)；Flutter/Dart 依赖的许可也可在应用内「关于软件 → 开源许可」查看。`2.7.1` 的音量平衡额外随包分发了下面这些原生组件：

| 组件 | 用途与版本 | 许可与声明 |
|---|---|---|
| [FFmpeg](https://github.com/FFmpeg/FFmpeg) `libavfilter` 的 `dynaudnorm` | 实时动态音量平衡；Android 库内报告 `LGPL-3.0-or-later`；Windows 完整构建启用 `--enable-gpl --enable-version3`，随包 FFmpeg 为 `GPL-3.0-or-later` | 默认许可为 LGPL-2.1-or-later；具体构建以对应源码与许可文本为准 |
| [mpv / libmpv](https://github.com/mpv-player/mpv) | 播放引擎；Windows 来自 [shinchiro/mpv-winbuild-cmake 20261210](https://github.com/shinchiro/mpv-winbuild-cmake/releases/tag/20261210)（`v0.42.0-269-gafd386480`，未修改）；Android 来自 [Predidit/libmpv-android-video-build](https://github.com/Predidit/libmpv-android-video-build) 重建版（`v0.41.0-1153-gc3ac7f395-dirty`） | mpv 默认 GPL-2.0-or-later（部分构建可为 LGPL-2.1-or-later）；Android 构建脚本为 MIT |
| [media_kit](https://github.com/media-kit/media-kit) | libmpv 的 Flutter 封装，使用 Predidit fork `733f5d6b87fdec8773bd13b89225cbd54df2ccc3` 的本地副本 | MIT；本地副本的 `LICENSE` 随 Flutter 许可页提供 |

原生库的完整来源说明、对应源码链接、二进制 SHA-256 和许可文本见 [`licenses/mpv-ffmpeg/NOTICE.md`](licenses/mpv-ffmpeg/NOTICE.md) 及同目录下的 `mpv-*`、`FFmpeg-*` 文件；这些文本也已注册到应用内开源许可页。Windows 完整版 libmpv 依赖系统中的 Vulkan 运行库（`vulkan-1.dll`）。分发本仓库构建产物时，请保留 `LICENSE`、`licenses/mpv-ffmpeg/` 以及本节的来源说明，并遵守 GPL/LGPL 对对应源码和许可证保留的要求。本项目不是法律意见书；如再分发，请自行确认所用构建的完整许可与源码提供方式。

## 免责声明

本项目基于 GNU 通用许可证第 3 版（GPL-3.0）授权。**不提供任何视频内容**，
不内嵌视频文件、字幕或账号，规则只描述公开站点的搜索、章节与播放接口。

不保证适用性、可靠性或准确性。在法律允许的最大范围内，作者与贡献者不承担任何因使用
本软件而产生的直接、间接、偶然、特殊或后果性损害赔偿责任。

使用本项目需遵守所在地法律法规，不得进行任何侵犯第三方知识产权的行为。

## 致谢

图标来自 [Yuquanaaa](https://www.pixiv.net/users/66219277) 发表在
[Pixiv](https://www.pixiv.net/artworks/116666979) 上的作品，版权归原作者所有，
本项目已获授权使用。**该图标不是自由使用的**，未经原作者明确授权，任何人不得擅自使用、
复制、修改或分发。内嵌字体为 [Mi Sans](https://hyperos.mi.com/font/zh/details/sc/)，
由 [Xiaomi](https://www.mi.com/index.html) 开发并拥有版权。

上游生态里的这些项目撑起了本版绝大部分能力：[XpathSelector](https://github.com/simonkimi/xpath_selector)、
[弹弹play](https://www.dandanplay.com/)、[Bangumi](https://bangumi.tv/)、
[Anime4K](https://github.com/bloc97/Anime4K)、[SyncPlay](https://github.com/Syncplay/syncplay)、
[trace.moe](https://trace.moe)、[media-kit](https://github.com/media-kit/media-kit)、
[avbuild](https://github.com/wang-bin/avbuild)、[hive](https://github.com/isar/hive)，
以及 [上游所有贡献者](https://github.com/Predidit/Kazumi/graphs/contributors)。

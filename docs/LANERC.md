# Lanerc（fork 专用适配）

这个 fork 内置了一份 Lanerc App 协议适配。配套的 Lanerc 规则 JSON 文件不随本仓库上传，
需要自行准备后导入；未导入包含 `lanercConfig.enabled = true` 的规则时不会启用适配。
它不是普通的上游 Kazumi API 规则：需要安装本 fork 构建的客户端，官方
Kazumi 或上游 Kazumi Plus 不认识 `lanercConfig`。

## 使用

1. 安装本 fork 构建，导入自行准备的 Lanerc 规则，启用规则。
2. 搜索和选集不需要账号，直接搜索即可。
3. 选择剧集播放。当前实测未登录的 `app/v2/play` 就能返回可用正片地址。
   Lanerc 会用 `/image-adcluemagicsite/...png` 这类广告样式路径和
   `image/png` 响应头隐藏真正的 MP4；适配器会读取前 512 字节验证视频魔数后放行。
4. 如果之后某集或线路确实返回了不可播放的广告素材，可以再使用可选的后备登录：
   - 打开「设置 → 规则账号」，找到 Lanerc，设置 Lanerc 账号；
   - 或点同一卡片的「游客验证」，按图片选择正确选项。
   两者只是取不到正片时的后备路径，不是当前正常播放的前提。
5. 搜索会优先精确匹配：标题忽略空格、大小写和常见标点后比较。若存在
   精确匹配（例如搜索「学生会也有洞」命中「学生会也有洞！」），只保留这些条目；
   没有精确命中时保留上游的模糊搜索结果，以支持只输入部分关键词。
6. 播放时自动获取 Lanerc 自身的弹幕（`app/chat/barragev2`），并将滚动、
   顶部、底部位置映射到 Kazumi 弹幕类型。Lanerc 弹幕失败或为空时才回退到
   原有的弹弹play 匹配流程；若已有弹幕数据，不再弹出加载失败提示。

账号密码只保存在本机原有的 `pluginCredentials` 存储中，不会写进规则、
日志或提交到仓库。游客凭据也保存在同一个本地存储。

## 适配范围

`lanercConfig.enabled = true` 时，规则引擎会改用内置的 `LanercRuleEngine`：

- DoH TXT 节点发现、内置回退节点与 10 分钟缓存；
- 搜索（`app/vod/search`）、v2 详情（`app/v2/vod/:id`，失败时回退旧详情）的
  `code=201` 响应解密；
- 详情响应中的线路、剧集和 `resource_id` 映射；
- 账号登录（`app/user/login`，字段 `account` / `pwd`）与访问 Token 储存；
  登录密码按要求提交小写 MD5，服务端返回的 `token` 原样放入 `Authorization`
  请求头（不加 `Bearer ` 前缀）；
- 游客验证码（签名的 `app/v2/guest/captcha` / `app/v2/guest/credential`）
  及游客取流（`app/v2/guest/play`）；
- 弹幕（`app/chat/barragev2?vid=<作品ID>&vod=<集数>`）及颜色/位置转换；
- `app/v2/play` 的 protobuf 外包装和 AES-256-GCM 解密；对广告样式 URL
  嗅探真实媒体魔数，避免把伪装成 PNG 的 MP4 正片误当成广告过滤掉。

规则里的 `searchApiConfig` / `chapterApiConfig` 只是仍兼容规则编辑器展示的
普通 API 配置；在这个适配开启时不会用它去直接解析加密响应。规则中的
`auth.enabled` 仍用于显示规则账号入口和发起登录，`auth` 下的普通模板字段
不执行 Lanerc 的加密登录流程。

可选的 `lanercConfig.apiHost` 可以手动固定 API 根地址（必须是 HTTPS）。默认留空，
使用 DoH 自动发现。当前已知回退节点来自客户端协议，节点失效时会尝试下一个。

## 说明

- 上游 Kazumi 不识别 `auth` 或 `chapterApiConfig.play`，本适配不依赖这两个
  字段；所有新能力都只在本 fork 内生效。
- 不支持刷新 Token 的接口（上游实现的公开逆向资料也没有给出 refresh 接口）。
  Token 被播放接口拒绝时会重新登录一次；游客凭证失效会清除并要求重新验证。
- 只处理外部可见的播放协议，不包含广告、社区、签到等 APK 功能。

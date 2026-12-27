# discourse-captcha-guard

场景化人机验证插件 for Discourse。可按场景分别启用验证码，支持四种验证方式，全部校验在服务端完成。

- 支持 **算式图片验证码**（内置，零外部依赖）、**Cloudflare Turnstile**、**[阿里云验证码 2.0](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf)**、**[腾讯云验证码](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535)**
- 覆盖 **注册 / 登录 / 首次发帖 / 每次发帖 / 私信** 五类场景，后台逐一开关
- 不修改任何 Discourse 核心文件，纯官方扩展 API
- 不引入任何新 gem（[阿里云](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf)/[腾讯云](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) 签名用 Ruby 标准库实现）
- 多语言：简体中文、繁體中文、English、Español、日本語、한국어、Русский、tiếng Việt

> [English Documentation](README_EN.md)

作者博客：<https://blog.zeruns.com/> ｜ 演示论坛：<https://bbs.eeclub.top/> ｜ 本项目由 AI 开发

## 相关教程

- Discourse 论坛搭建教程，零基础部署 Discourse 开源社区论坛网站：<https://blog.zeruns.com/archives/919.html>
- Discourse AI 配置教程，使用硅基流动 API，免费开启 AI 功能：<https://blog.zeruns.com/archives/917.html>
- 【开源】Discourse 回帖可见/登录可见插件（discourse-reply-to-view），回复解锁隐藏内容：<https://blog.zeruns.com/archives/957.html>

## 环境要求

- Discourse **3.4+**（验证于 v2026.9.0-latest / Debian 13 / Ruby 4.0）
- Redis **6.2+**（使用 `GETDEL` 原子消费；低版本自动回退为 `GET`+`DEL`）
- 仅算式验证码无需任何外部服务

## 一、支持的验证方式

| Provider | 说明 | 需要的凭据 |
| --- | --- | --- |
| `arithmetic` | 内置算式图片（随机加减法，可含乘法），SVG 生成，无外部依赖 | 无 |
| `turnstile` | Cloudflare Turnstile，支持 managed / non-interactive / invisible | Site Key + Secret Key |
| `aliyun` | [阿里云验证码 2.0](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf)：滑块、拼图、一点即过、图像复原、无痕验证 | 身份标（prefix）、场景 ID、RAM AccessKey |
| `tencent` | [腾讯云验证码](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535)：滑动拼图、文字点选、图形点选、无感验证、智能免验证、语音 | CaptchaAppId、AppSecretKey、API SecretId/SecretKey |

> ⚠️ **算式验证码强度有限**（可被 OCR / 打码平台破解），定位是防初级脚本。对抗专业刷量请使用行为验证码（Turnstile / [阿里云](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf) / [腾讯云](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535)）。

## 界面截图

### 管理后台 · 插件设置

![管理后台插件设置](docs/screenshots/admin-settings.png)

### 算式图片验证码（注册 / 登录 / 发帖拦截弹窗）

![算式图片验证码](docs/screenshots/captcha-arithmetic.png)

### 验证通过后进入邮箱验证码步骤

![邮箱验证码步骤](docs/screenshots/signup-code-step.png)

### 已安装插件列表

![已安装插件列表](docs/screenshots/admin-plugins.png)

## 二、场景与判定规则

| 场景 | 设置项 | 默认 |
| --- | --- | --- |
| 注册 | `captcha_guard_on_signup` | 开 |
| 登录 | `captcha_guard_login_mode` = `never` / `after_failures` / `always` | `after_failures`（3 次失败后） |
| 首次发帖 | `captcha_guard_on_first_post`（判定 `post_count == 0`） | 开 |
| 每次发帖 | `captcha_guard_on_every_post` | 关 |
| 私信 | `captcha_guard_on_pm` | 关 |

### 各注册/登录入口的覆盖情况

| 入口 | 是否验证 | 说明 |
| --- | --- | --- |
| 邮箱验证码注册（`POST /session/login-code`，`signup=true`） | ✅ | 在**发送验证码邮件之前**校验，同时防止邮件轰炸 |
| 邮箱验证码重发 | 豁免 | 按邮箱签发短期通行证，避免重复验证 |
| 完整注册表单（`POST /u`） | ✅ | 走 `UsersController#create` |
| 密码登录（`POST /session`） | ✅ | 按 `captcha_guard_login_mode` 策略 |
| 邀请链接注册 | 豁免 | 邀请码本身即信任凭证，由核心校验 |
| 社交登录（Google / GitHub 等） | 豁免 | 身份已由第三方验证，与官方插件行为一致 |
| API Key 请求 | 豁免 | 服务端 `is_api?` 判断 |

### 豁免规则（优先级高于场景开关）

- 管理员 / 版主（staff）与系统用户
- 信任等级 ≥ `captcha_guard_trust_level_exempt`（默认 2；设为 0 关闭）
- `captcha_guard_exempt_groups` 指定群组成员
- API Key 请求（`is_api?`）
- 验证通过后的短期通行证：`captcha_guard_pass_ttl_minutes`（默认 30 分钟）

> 私信判定：仅在 `captcha_guard_on_pm` 开启时才验证，避免打扰正常沟通。

## 三、安全设计

```
客户端                     服务端
  │  取挑战 / 交互验证        │
  ├─────────────────────────►│  ① 需求判定（场景 + 豁免 + 通行证）
  │                          │  ② Provider 路由
  │  token                   │  ③ 厂商校验（带签名）
  ├─────────────────────────►│  ④ 三分法收敛 → 放行 / 拦截 / 容灾
```

1. **服务端唯一权威**：前端只负责 UX，所有 token 都由服务端校验。
2. **一次性 + 短 TTL**：算式挑战 2 分钟、proof 5 分钟；厂商 token 额外记录防重放标记。
3. **答案不落明文**：算式答案只存 `SHA256` 摘要；Redis key 对 token/登录名做哈希。
4. **三分法容灾**：严格区分「厂商拒绝」与「调用异常」——
   - `failed`（厂商明确拒绝）→ **一定拦截**
   - `transient`（超时 / 5xx / 未配置）→ 由 `captcha_guard_fail_open` 决定（默认放行）
   避免第三方故障导致全站无法登录或发帖。
5. **登录失败计数**：密码错误时累加（1 小时窗口），达阈值才要求验证，兼顾安全与体验。
6. **密钥隔离**：全部密钥为 `secret: true` 设置项，不下发到客户端。

## 四、安装

### 方式 A：git（推荐）

编辑 `containers/app.yml`：

```yaml
hooks:
  after_code:
    - exec:
        cd: $home/plugins
        cmd:
          - git clone https://github.com/zeruns/discourse-captcha-guard.git
```

```bash
cd /var/www/discourse   # 或 /var/discourse
./launcher rebuild app
```

### 方式 B：本地目录（临时验证）

```bash
docker cp discourse-captcha-guard app:/var/www/discourse/plugins/
./launcher rebuild app
```

> 前端资产需要编译，**必须 rebuild**，`restart` 不会生效。

## 五、配置

管理后台 → 设置 → 插件 → **discourse-captcha-guard**。

### 通用

| 设置 | 默认 | 说明 |
| --- | --- | --- |
| `captcha_guard_enabled` | false | 总开关 |
| `captcha_guard_provider` | arithmetic | 验证方式 |
| `captcha_guard_fail_open` | true | 厂商异常时放行 |
| `captcha_guard_always_challenge` | false | 强制交互，忽略厂商免验证 |
| `captcha_guard_yield_to_official` | true | 官方 discourse-captcha 启用时让位 |

### Cloudflare Turnstile

1. Cloudflare 控制台 → Turnstile → 添加站点，获取 Site Key / Secret Key
2. 填入 `captcha_guard_turnstile_site_key` / `captcha_guard_turnstile_secret_key`
3. `captcha_guard_turnstile_mode` 选 managed（推荐）

### [阿里云验证码 2.0](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf)

阿里云验证码产品开通地址：[https://www.aliyun.com/product/security/captcha?userCode=jdjc69nf](https://www.aliyun.com/product/security/captcha?userCode=jdjc69nf)

1. 控制台开通「验证码 2.0」，创建 **Web/H5** 验证场景，记录 **场景 ID**
2. 概览页获取 **身份标（prefix）**
3. 创建 **RAM 子账号**，授予 `AliyunYundunAFSFullAccess`，生成 AccessKey
4. 填入：

| 设置 | 对应 |
| --- | --- |
| `captcha_guard_aliyun_prefix` | 身份标 |
| `captcha_guard_aliyun_scene_id` | 场景 ID（无痕 + 拼图） |
| `captcha_guard_aliyun_scene_id_quick` | 场景 ID（一点即过，可选） |
| `captcha_guard_aliyun_access_key_id` | RAM AccessKeyId |
| `captcha_guard_aliyun_access_key_secret` | RAM AccessKeySecret |
| `captcha_guard_aliyun_region` | cn（上海）/ sgp（新加坡） |

> ⚠️ 必须使用 **RAM 子账号**，禁止主账号 AccessKey。
> ⚠️ 客户端 `region` 与服务端 endpoint 必须匹配，否则校验会失败。

### [腾讯云验证码](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535)

腾讯云验证码产品开通地址：[https://cloud.tencent.com/act/cps/redirect?redirect=10717&cps_key=69aab81d20a9e10e5ad56107d5303535](https://cloud.tencent.com/act/cps/redirect?redirect=10717&cps_key=69aab81d20a9e10e5ad56107d5303535)

1. 控制台创建验证应用，记录 **CaptchaAppId** 与 **AppSecretKey**
2. 在「访问管理」创建 API 密钥，记录 **SecretId / SecretKey**（与上面的 AppSecretKey 不同）
3. 填入：

| 设置 | 对应 |
| --- | --- |
| `captcha_guard_tencent_captcha_app_id` | CaptchaAppId |
| `captcha_guard_tencent_app_secret_key` | AppSecretKey |
| `captcha_guard_tencent_secret_id` | API SecretId |
| `captcha_guard_tencent_secret_key` | API SecretKey |

> 验证方式（智能免验证 / 无感验证 / 滑动拼图 / 文字点选等）在[腾讯云](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535)控制台配置，插件透传。

## 六、运行测试

```bash
docker exec -u discourse app bash -lc "cd /var/www/discourse && \
  LOAD_PLUGINS=1 SKIP_MULTISITE=1 RAILS_ENV=test bin/rails db:migrate"
docker exec -u discourse app bash -lc "cd /var/www/discourse && \
  SKIP_MULTISITE=1 RAILS_ENV=test bin/rspec plugins/discourse-captcha-guard/spec/"
```

覆盖：算式出题/校验/防重放/错题作废、场景与豁免判定、登录策略、发帖拦截（含合法 token 放行、staff 豁免、关闭插件不拦截）、容灾三分法、签名格式不变量。

## 七、故障排查

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| 页面无验证码 | 插件未启用 / provider 未配置 / 官方插件互斥 | 检查总开关与密钥；确认 `discourse_captcha_enabled` 已关闭 |
| [阿里云](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf)始终失败 | region 与 endpoint 不匹配；RAM 无权限；用了主账号 AccessKey | 核对 region；检查 `AliyunYundunAFSFullAccess` |
| [腾讯云](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) `AuthFailure` | SecretId/SecretKey 错误（不是 AppSecretKey） | 重新生成 API 密钥 |
| [腾讯云](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) `UnauthorizedOperation.Unauthorized`（无有效套餐包/账户已欠费） | 未开通验证码套餐或账户欠费；前端表现为 `cap_union_prehandle` 403、SDK 降级返回 `trerror` 容灾票据 | 在腾讯云控制台开通验证码套餐 |
| [腾讯云](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) SDK 报 "constructor ... passed incorrectly" | appId 传了 Number 而非 String | 升级到 v1.0.2+ |
| [阿里云](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf) `InvalidAccessKeyId` / `Signature not matched` | AccessKeyId 无效或 AccessKeySecret 不配对（注意：身份标 prefix 不是 AccessKeyId） | 用 RAM 子账号的 AccessKeyId + AccessKeySecret |
| 登录被卡住 | `fail_open=false` 且厂商不可达 | 改为 `true` 或修复网络 |
| 发帖频繁要求验证 | `pass_ttl_minutes=0` | 调整为 30 |

查看日志：

```bash
docker exec app tail -f /var/www/discourse/log/production.log | grep captcha-guard
```

## 八、已知限制

1. 算式验证码可被专业打码平台破解，仅作初级防护
2. [阿里云](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf)/[腾讯云](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) 的签名实现需真实凭据联调验证（单元测试只覆盖格式不变量）
3. 邮箱验证码登录流程（`create_login_code`）当前未接入，仅在最终注册时校验
4. 移动端 App 走 API Key 时豁免（服务端 `is_api?` 判断）

## 九、更新日志

### v1.0.4

- **修复：点击「登录」按钮没有任何反应**（Discourse 2027 新版前端）。核心模板把 `@controller.localLogin` 作为普通参数传给 `<LocalLoginForm>`，组件以 `this.args.login()` 调用，插件覆盖的普通原型方法因此丢失 `this`，`super.localLogin()` 访问私有字段抛 `TypeError`，请求发不出去。现改为用 getter 返回绑定到控制器实例的包装函数
- 兼容检查：Composer 场景（`service:composer.save` 由核心内部 `this.save()` 调用）不受影响，无需改动

### v1.0.3

- 新增 6 种语言：Español、日本語、한국어、Русский、tiếng Việt、繁體中文（现共 8 种，含后台设置描述）

### v1.0.2

- **修复：[腾讯云](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) SDK 构造函数参数类型错误**（appId 需传字符串，传数字会抛
  "The parameter of the constructor of the Captcha is passed incorrectly"，
  表现为前端「验证码加载失败」）
- **修复：[腾讯云](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) 加载时机**——`window.TencentCaptcha` 在主脚本之后异步赋值，
  改为轮询等待全局对象（三家 SDK 统一）
- **修复：[腾讯云](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) 账户级错误被误判为验证失败**（未开通套餐/欠费时会把所有
  正常用户拦死），改为按 transient 走容灾策略
- 新增后台「问题检查」：所选提供商凭据缺失时告警
- 补充排查文档：[阿里云](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf) AccessKey/Secret 校验、[腾讯云](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) 套餐 403 等


### v1.0.1

- **修复：开启邮箱验证码登录的站点注册不受保护**。该类站点注册走
  `POST /session/login-code`（发码 → 校验 → 建号），不经过 `UsersController#create`，
  原实现完全无效。现改为在**发送验证码前**校验，并支持重发复用通行证
- 邀请链接与社交登录豁免验证
- 测试 42 → 46 个

### v1.0.0

- 首个版本：四家 Provider、五类场景、豁免与短期通行证、三分法容灾、中英双语

## 许可证

本项目采用 [GPL-3.0](LICENSE) 开源协议。

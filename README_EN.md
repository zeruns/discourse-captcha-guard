# discourse-captcha-guard

Scenario-based human verification for Discourse. Enable CAPTCHA per scenario, with four providers, all validated server-side.

- Supports **built-in arithmetic image CAPTCHA** (zero dependencies), **Cloudflare Turnstile**, **[Alibaba Cloud Captcha 2.0](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf)**, and **[Tencent Cloud Captcha](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535)**
- Covers **signup / login / first post / every post / private message** — each toggleable in admin
- No core files modified; official extension APIs only
- No new gems ([Alibaba](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf) and [Tencent](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) signatures implemented with Ruby stdlib)
- Languages: 简体中文, 繁體中文, English, Español, 日本語, 한국어, Русский, tiếng Việt

> [中文文档](README.md)

Author's blog: <https://blog.zeruns.com/> ｜ Demo forum: <https://bbs.eeclub.top/> ｜ Developed with AI

## Related Tutorials (Chinese)

- Discourse setup guide — deploy an open-source community forum from scratch: <https://blog.zeruns.com/archives/919.html>
- Discourse AI configuration guide — enable AI features for free with SiliconFlow API: <https://blog.zeruns.com/archives/917.html>
- [Open Source] Discourse reply-to-view / login-to-view plugin (discourse-reply-to-view) — unlock hidden content by replying: <https://blog.zeruns.com/archives/957.html>

## Requirements

- Discourse **3.4+** (verified on v2026.9.0-latest / Debian 13 / Ruby 4.0)
- Redis **6.2+** (uses `GETDEL` for atomic consumption; falls back to `GET`+`DEL`)
- Only the arithmetic provider needs no external service

## 1. Supported Providers

| Provider | Notes | Credentials |
| --- | --- | --- |
| `arithmetic` | Built-in arithmetic image (random add/subtract, optional multiply), SVG rendered, zero dependencies | none |
| `turnstile` | Cloudflare Turnstile: managed / non-interactive / invisible | Site Key + Secret Key |
| `aliyun` | [Alibaba Cloud Captcha 2.0](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf): slider, puzzle, one-click, image restore, invisible | prefix, scene ID, RAM AccessKey |
| `tencent` | [Tencent Cloud Captcha](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535): slide puzzle, text click, graphic click, passive, smart skip, voice | CaptchaAppId, AppSecretKey, API SecretId/SecretKey |

> ⚠️ **The arithmetic CAPTCHA has limited strength** (defeatable by OCR / CAPTCHA-solving services). It is a first-line defense against simple scripts. Use behavioral providers (Turnstile / [Alibaba](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf) / [Tencent](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535)) against professional abuse.

## Screenshots

### Admin · Plugin settings

![Admin plugin settings](docs/screenshots/admin-settings.png)

### Arithmetic CAPTCHA (signup / login / post modal)

![Arithmetic CAPTCHA](docs/screenshots/captcha-arithmetic.png)

### After verification: email code step

![Email code step](docs/screenshots/signup-code-step.png)

### Installed plugins list

![Installed plugins list](docs/screenshots/admin-plugins.png)

## 2. Scenarios and Rules

| Scenario | Setting | Default |
| --- | --- | --- |
| Signup | `captcha_guard_on_signup` | on |
| Login | `captcha_guard_login_mode` = `never` / `after_failures` / `always` | `after_failures` (after 3 failures) |
| First post | `captcha_guard_on_first_post` (`post_count == 0`) | on |
| Every post | `captcha_guard_on_every_post` | off |
| Private message | `captcha_guard_on_pm` | off |

### Entry points covered

| Entry | Protected | Notes |
| --- | --- | --- |
| Email-code signup (`POST /session/login-code`, `signup=true`) | ✅ | Validated **before the code email is sent**, also prevents mail bombing |
| Email-code resend | Exempt | A short-lived per-email pass avoids re-verification |
| Full signup form (`POST /u`) | ✅ | Goes through `UsersController#create` |
| Password login (`POST /session`) | ✅ | Per `captcha_guard_login_mode` |
| Invite signup | Exempt | The invite key is itself a trust credential |
| Social login (Google / GitHub, …) | Exempt | Identity already verified by the provider |
| API key requests | Exempt | Server-side `is_api?` |

### Exemptions (take precedence over scenario toggles)

- Staff (admin / moderator) and the system user
- Trust level ≥ `captcha_guard_trust_level_exempt` (default 2; 0 disables)
- Members of `captcha_guard_exempt_groups`
- API key requests (`is_api?`)
- Short-lived pass after a successful check: `captcha_guard_pass_ttl_minutes` (default 30)

## 3. Security Design

```
Client                          Server
  │  get challenge / interact    │
  ├─────────────────────────────►│  ① scenario check (scene + exemption + pass)
  │                              │  ② provider routing
  │  token                       │  ③ vendor verification (signed)
  ├─────────────────────────────►│  ④ tri-state decision → allow / block / fail-open
```

1. **Server is the only authority.** The client only provides UX; every token is verified server-side.
2. **One-time, short TTL.** Arithmetic challenges live 2 minutes, proofs 5 minutes; vendor tokens get a replay-guard marker.
3. **No plaintext answers.** Arithmetic answers are stored as SHA256 digests; Redis keys hash tokens and logins.
4. **Tri-state failover.** A vendor's explicit rejection always blocks; a call-level failure (timeout / 5xx / unconfigured) is governed by `captcha_guard_fail_open` (default allow) so a vendor outage cannot lock users out.
5. **Login failure counting.** Failures accumulate in a 1-hour window; the CAPTCHA is required only after the threshold, balancing security and UX.
6. **Secrets isolated.** All keys are `secret: true` settings and never serialized to the client.

## 4. Installation

### Option A: git (recommended)

Edit `containers/app.yml`:

```yaml
hooks:
  after_code:
    - exec:
        cd: $home/plugins
        cmd:
          - git clone https://github.com/zeruns/discourse-captcha-guard.git
```

```bash
cd /var/discourse
./launcher rebuild app
```

### Option B: local directory (temporary)

```bash
docker cp discourse-captcha-guard app:/var/www/discourse/plugins/
./launcher rebuild app
```

> Frontend assets must be compiled — **rebuild**, not `restart`.

## 5. Configuration

Admin → Settings → Plugins → **discourse-captcha-guard**.

### General

| Setting | Default | Description |
| --- | --- | --- |
| `captcha_guard_enabled` | false | Master switch |
| `captcha_guard_provider` | arithmetic | Verification method |
| `captcha_guard_fail_open` | true | Allow action on vendor failure |
| `captcha_guard_always_challenge` | false | Force interaction, ignore vendor trusted-skip |
| `captcha_guard_yield_to_official` | true | Yield to the official discourse-captcha plugin |

### Cloudflare Turnstile

1. Cloudflare dashboard → Turnstile → add a site, copy Site Key / Secret Key
2. Fill `captcha_guard_turnstile_site_key` / `captcha_guard_turnstile_secret_key`
3. Set `captcha_guard_turnstile_mode` to `managed` (recommended)

### [Alibaba Cloud Captcha 2.0](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf)

Alibaba Cloud Captcha product activation URL: [https://www.aliyun.com/product/security/captcha?userCode=jdjc69nf](https://www.aliyun.com/product/security/captcha?userCode=jdjc69nf)

1. Enable Captcha 2.0, create a **Web/H5** scene, note the **scene ID**
2. Copy the **prefix** (身份标) from the console overview page
3. Create a **RAM user** with `AliyunYundunAFSFullAccess`, generate an AccessKey
4. Fill:

| Setting | Value |
| --- | --- |
| `captcha_guard_aliyun_prefix` | prefix (身份标) |
| `captcha_guard_aliyun_scene_id` | scene ID (invisible + puzzle) |
| `captcha_guard_aliyun_scene_id_quick` | scene ID (one-click, optional) |
| `captcha_guard_aliyun_access_key_id` | RAM AccessKeyId |
| `captcha_guard_aliyun_access_key_secret` | RAM AccessKeySecret |
| `captcha_guard_aliyun_region` | `cn` (Shanghai) / `sgp` (Singapore) |

> ⚠️ Always use a **RAM sub-account**, never the root AccessKey.
> ⚠️ The client `region` and server endpoint must match, or verification fails.

### [Tencent Cloud Captcha](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535)

Tencent Cloud Captcha product activation URL: [https://cloud.tencent.com/act/cps/redirect?redirect=10717&cps_key=69aab81d20a9e10e5ad56107d5303535](https://cloud.tencent.com/act/cps/redirect?redirect=10717&cps_key=69aab81d20a9e10e5ad56107d5303535)

1. Create a Captcha app, note **CaptchaAppId** and **AppSecretKey**
2. In Access Management, create an API key pair, note **SecretId / SecretKey** (different from AppSecretKey)
3. Fill:

| Setting | Value |
| --- | --- |
| `captcha_guard_tencent_captcha_app_id` | CaptchaAppId |
| `captcha_guard_tencent_app_secret_key` | AppSecretKey |
| `captcha_guard_tencent_secret_id` | API SecretId |
| `captcha_guard_tencent_secret_key` | API SecretKey |

> Verification modes (smart skip / passive / slide puzzle / text click, …) are configured in the [Tencent](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) console; the plugin passes them through.

## 6. Running Tests

```bash
docker exec -u discourse app bash -lc "cd /var/www/discourse && \
  LOAD_PLUGINS=1 SKIP_MULTISITE=1 RAILS_ENV=test bin/rails db:migrate"
docker exec -u discourse app bash -lc "cd /var/www/discourse && \
  SKIP_MULTISITE=1 RAILS_ENV=test bin/rspec plugins/discourse-captcha-guard/spec/"
```

Covers: arithmetic generation/verification/replay/wrong-answer invalidation, scenario and exemption rules, login policies, post blocking (valid token, staff exemption, disabled plugin), the email-code signup path (including "no email sent"), tri-state failover, and signature format invariants.

## 7. Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| No CAPTCHA shown | Plugin disabled / provider unconfigured / official plugin conflict | Check the master switch and keys; disable `discourse_captcha_enabled` |
| [Alibaba](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf) always fails | region/endpoint mismatch; RAM lacks permission; root AccessKey used | Verify region and `AliyunYundunAFSFullAccess` |
| [Tencent](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) `AuthFailure` | Wrong SecretId/SecretKey (not AppSecretKey) | Regenerate the API key |
| [Tencent](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) `UnauthorizedOperation.Unauthorized` (no package / arrears) | Captcha package not activated or account in arrears; frontend sees `cap_union_prehandle` 403 and the SDK falls back to a `trerror` ticket | Purchase a Captcha package in the Tencent console |
| [Tencent](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) SDK: "constructor ... passed incorrectly" | appId passed as Number instead of String | Upgrade to v1.0.2+ |
| [Alibaba](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf) `InvalidAccessKeyId` / `Signature not matched` | Invalid AccessKeyId or mismatched AccessKeySecret (the prefix is NOT the AccessKeyId) | Use the RAM user AccessKeyId + AccessKeySecret |
| Users locked out | `fail_open=false` and vendor unreachable | Set it to `true` or fix connectivity |
| CAPTCHA demanded too often | `pass_ttl_minutes=0` | Set it to 30 |
| Input box won't accept text | Stale cached JS after upgrade | Hard refresh (Ctrl+F5) |

Logs:

```bash
docker exec app tail -f /var/www/discourse/log/production.log | grep captcha-guard
```

## 8. Known Limitations

1. The arithmetic CAPTCHA can be defeated by professional solving services
2. [Alibaba](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf)/[Tencent](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) signature implementations still need live validation with real credentials (unit tests cover format invariants only)
3. Social logins and API-key requests are exempt by design
4. Mobile apps using an API key are exempt (server-side `is_api?`)

## 9. Changelog

### v1.0.4

- **Fix: clicking the "Log In" button did nothing** (Discourse 2027 frontend). The core template passes `@controller.localLogin` as a plain argument to `<LocalLoginForm>`, which calls it as `this.args.login()`. The plugin's plain prototype override therefore lost `this`, and `super.localLogin()` threw a `TypeError` on a private field, so no `POST /session` was ever sent. The override is now a getter that returns a wrapper bound to the controller instance
- Compatibility note: the composer scene (`service:composer.save`, called by core as `this.save()`) is unaffected

### v1.0.3

- Added 6 languages: Español, 日本語, 한국어, Русский, tiếng Việt, 繁體中文 (8 in total, including admin setting descriptions)

### v1.0.2

- **Fixed: [Tencent](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) SDK constructor argument type** — appId must be a string;
  passing a number throws "The parameter of the constructor of the Captcha is passed
  incorrectly" (surfaces as a frontend "CAPTCHA failed to load")
- **Fixed: [Tencent](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) SDK load timing** — `window.TencentCaptcha` is assigned
  asynchronously after the main script; now polls for the global (all three SDKs)
- **Fixed: [Tencent](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) account-level errors were treated as verification failure**
  (would block every user while the package is not activated / in arrears); now
  transient, governed by the failover policy
- Added admin problem check for missing provider credentials
- Troubleshooting docs: [Alibaba](https://www.aliyun.com/minisite/goods?userCode=jdjc69nf) AccessKey/Secret validation, [Tencent](https://cloud.tencent.com/act/cps/redirect?redirect=2446&cps_key=69aab81d20a9e10e5ad56107d5303535) package 403, etc.


### v1.0.1

- **Fixed: signup unprotected on sites using email-code login.** Those sites sign up via
  `POST /session/login-code` (send code → verify → create account), bypassing
  `UsersController#create`. Now validated **before the code email is sent**, with a
  per-email pass so resends do not require re-verification
- Exempt invite signups and social logins
- **Fixed: the answer input could not accept typing** (a `keydown` handler was calling
  `preventDefault` on every keystroke; now only Enter is intercepted)
- Tests 42 → 46

### v1.0.0

- Initial release: four providers, five scenarios, exemptions and short-lived passes,
  tri-state failover, bilingual UI

## License

Licensed under the [GPL-3.0](LICENSE) license.

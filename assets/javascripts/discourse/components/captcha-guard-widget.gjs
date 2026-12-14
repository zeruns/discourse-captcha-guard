import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { on } from "@ember/modifier";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import loadScript from "discourse/lib/load-script";
import { i18n } from "discourse-i18n";
import ArithmeticCaptcha from "./arithmetic-captcha";

const TURNSTILE_SCRIPT =
  "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit";
const ALIYUN_SCRIPT =
  "https://o.alicdn.com/captcha-frontend/aliyunCaptcha/AliyunCaptcha.js";
const TENCENT_SCRIPT = "https://turing.captcha.qcloud.com/TCaptcha.js";

/**
 * 第三方验证码组件（Turnstile / 阿里云 2.0 / 腾讯云）
 *
 * 统一契约：验证成功后通过 @onToken 回传字符串 token。
 *   - Turnstile：直接回传 token
 *   - 阿里云：回传 captchaVerifyParam（JSON 字符串）
 *   - 腾讯云：回传 {"ticket":..,"randstr":..} 的 JSON 字符串
 * 服务端只需拿到这个字符串即可校验，接口与厂商实现解耦。
 */
export default class CaptchaGuardWidget extends Component {
  @tracked error = null;
  @tracked loading = false;
  @tracked ready = false;

  widgetInstance = null;

  get isArithmetic() {
    return this.args.provider === "arithmetic";
  }

  get settings() {
    return this.args.settings || {};
  }

  @action
  async setup(element) {
    this.loading = true;
    this.error = null;

    try {
      switch (this.args.provider) {
        case "turnstile":
          await this.#setupTurnstile(element);
          break;
        case "aliyun":
          await this.#setupAliyun();
          break;
        case "tencent":
          await this.#setupTencent();
          break;
        default:
          this.error = i18n("captcha_guard.not_configured");
      }
      this.ready = true;
    } catch (e) {
      // eslint-disable-next-line no-console
      console.warn("[captcha-guard] widget setup failed", e);
      this.error = i18n("captcha_guard.load_failed");
    } finally {
      this.loading = false;
    }
  }

  @action
  showTencentAgain() {
    this.widgetInstance?.show?.();
  }

  @action
  teardown() {
    try {
      if (this.args.provider === "turnstile" && this.widgetInstance) {
        window.turnstile?.remove?.(this.widgetInstance);
      }
      if (this.args.provider === "aliyun" && this.widgetInstance?.destroy) {
        this.widgetInstance.destroy();
      }
    } catch {
      // 忽略清理异常
    }
  }

  // ---------------- Turnstile ----------------
  async #setupTurnstile(element) {
    await loadScript(TURNSTILE_SCRIPT);

    if (!window.turnstile) {
      throw new Error("turnstile unavailable");
    }

    this.widgetInstance = window.turnstile.render(element, {
      sitekey: this.settings.site_key,
      theme: "auto",
      callback: (token) => this.args.onToken?.(token),
      "expired-callback": () => {},
      "error-callback": () => {
        this.error = i18n("captcha_guard.load_failed");
      },
    });
  }

  // ---------------- 阿里云 2.0 ----------------
  async #setupAliyun() {
    // 必须在加载脚本之前设置全局配置
    window.AliyunCaptchaConfig = {
      region: this.settings.region || "cn",
      prefix: this.settings.prefix,
    };

    await loadScript(ALIYUN_SCRIPT);

    if (typeof window.initAliyunCaptcha !== "function") {
      throw new Error("aliyun captcha unavailable");
    }

    const lang = (document.documentElement.lang || "zh").toLowerCase();
    const language = lang.startsWith("zh")
      ? lang.includes("tw") || lang.includes("hk")
        ? "tw"
        : "cn"
      : "en";

    window.initAliyunCaptcha({
      SceneId: this.settings.scene_id,
      mode: "popup",
      element: "#captcha-guard-aliyun-element",
      button: "#captcha-guard-aliyun-button",
      // 验证成功回调：拿到 captchaVerifyParam 交给业务层
      captchaVerifyCallback: (captchaVerifyParam) => {
        this.args.onToken?.(captchaVerifyParam);
        // 告知 SDK 业务侧已接收，避免重复弹出
        return Promise.resolve({ captchaResult: true, bizResult: true });
      },
      onBizResultCallback: () => {},
      getInstance: (instance) => {
        this.widgetInstance = instance;
      },
      slideStyle: { width: 320, height: 40 },
      language,
    });
  }

  // ---------------- 腾讯云 ----------------
  async #setupTencent() {
    await loadScript(TENCENT_SCRIPT);

    if (typeof window.TencentCaptcha !== "function") {
      throw new Error("tencent captcha unavailable");
    }

    const appId = Number(this.settings.captcha_app_id);
    this.widgetInstance = new window.TencentCaptcha(appId, (res) => {
      if (res.ret === 0 && res.ticket) {
        this.args.onToken?.(
          JSON.stringify({ ticket: res.ticket, randstr: res.randstr })
        );
      } else if (res.ret === 2) {
        // 用户主动关闭
        this.args.onCancel?.();
      } else {
        this.error = i18n("captcha_guard.load_failed");
      }
    });
    this.widgetInstance.show();
  }

  <template>
    {{#if this.isArithmetic}}
      <ArithmeticCaptcha @onToken={{@onToken}} />
    {{else}}
      <div
        class="captcha-guard-thirdparty"
        {{did-insert this.setup}}
        {{will-destroy this.teardown}}
      >
        {{#if this.error}}
          <div class="captcha-guard-error">{{this.error}}</div>
        {{/if}}

        {{#if (eq @provider "aliyun")}}
          <div id="captcha-guard-aliyun-element"></div>
          <button
            id="captcha-guard-aliyun-button"
            type="button"
            class="btn btn-primary"
          >
            {{i18n "captcha_guard.confirm"}}
          </button>
        {{/if}}

        {{#if (eq @provider "tencent")}}
          <p class="captcha-guard-hint">
            {{i18n "captcha_guard.loading"}}
          </p>
          <button
            type="button"
            class="btn btn-primary"
            {{on "click" this.showTencentAgain}}
          >
            {{i18n "captcha_guard.confirm"}}
          </button>
        {{/if}}

        {{#if (eq @provider "turnstile")}}
          <div class="captcha-guard-turnstile"></div>
        {{/if}}
      </div>
    {{/if}}
  </template>
}

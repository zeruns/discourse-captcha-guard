import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { ajax } from "discourse/lib/ajax";
import { i18n } from "discourse-i18n";

/**
 * 算式图片验证码组件
 *
 * 服务端以 data URI 返回 SVG，用 <img> 渲染（避免 htmlSafe 注入面）。
 * 答对后服务端返回一次性 proof token，交给上层提交。
 */
export default class ArithmeticCaptcha extends Component {
  @tracked dataUri = null;
  @tracked challengeId = null;
  @tracked answer = "";
  @tracked error = null;
  @tracked loading = false;

  @action
  async setup() {
    await this.refresh();
  }

  @action
  async refresh() {
    this.loading = true;
    this.error = null;
    this.answer = "";
    try {
      const data = await ajax("/captcha-guard/challenge.json");
      this.challengeId = data.id;
      this.dataUri = data.data_uri;
    } catch {
      this.error = i18n("captcha_guard.load_failed");
    } finally {
      this.loading = false;
    }
  }

  @action
  onInput(event) {
    this.answer = event.target.value;
  }

  // 只在按 Enter 时拦截默认行为，其余按键必须放行，
  // 否则输入框无法输入（曾在 keydown 上直接绑 submit 导致该问题）
  @action
  onKeydown(event) {
    if (event.key === "Enter") {
      event.preventDefault();
      this.submit();
    }
  }

  @action
  async submit() {
    if (this.loading || !this.answer.trim()) {
      return;
    }

    this.loading = true;
    this.error = null;

    try {
      const result = await ajax("/captcha-guard/arithmetic/verify.json", {
        type: "POST",
        data: { id: this.challengeId, answer: this.answer.trim() },
      });

      if (result.ok && result.token) {
        this.args.onToken?.(result.token);
      } else {
        this.error = i18n("captcha_guard.answer_wrong");
        await this.refresh();
      }
    } catch (e) {
      this.error =
        e?.jqXHR?.responseJSON?.error || i18n("captcha_guard.answer_wrong");
      await this.refresh();
    } finally {
      this.loading = false;
    }
  }

  <template>
    <div class="captcha-guard-arithmetic" {{didInsert this.setup}}>
      <label class="captcha-guard-label">
        {{i18n "captcha_guard.arithmetic_label"}}
      </label>

      <div class="captcha-guard-row">
        {{#if this.dataUri}}
          <img
            class="captcha-guard-image"
            src={{this.dataUri}}
            alt="captcha"
            width="160"
            height="56"
          />
        {{else}}
          <div class="captcha-guard-image captcha-guard-image--loading">
            {{i18n "captcha_guard.loading"}}
          </div>
        {{/if}}

        <button
          type="button"
          class="btn btn-default captcha-guard-refresh"
          disabled={{this.loading}}
          {{on "click" this.refresh}}
        >
          {{i18n "captcha_guard.refresh"}}
        </button>
      </div>

      <div class="captcha-guard-row">
        <input
          class="captcha-guard-input"
          type="text"
          inputmode="numeric"
          autocomplete="off"
          value={{this.answer}}
          placeholder={{i18n "captcha_guard.arithmetic_placeholder"}}
          {{on "input" this.onInput}}
          {{on "keydown" this.onKeydown}}
        />
        <button
          type="button"
          class="btn btn-primary captcha-guard-submit"
          disabled={{this.loading}}
          {{on "click" this.submit}}
        >
          {{if this.loading (i18n "captcha_guard.verifying") (i18n "captcha_guard.submit")}}
        </button>
      </div>

      {{#if this.error}}
        <div class="captcha-guard-error">{{this.error}}</div>
      {{/if}}
    </div>
  </template>
}

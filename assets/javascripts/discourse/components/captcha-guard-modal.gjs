import Component from "@glimmer/component";
import { action } from "@ember/object";
import { on } from "@ember/modifier";
import { i18n } from "discourse-i18n";
import DModal from "discourse/ui-kit/d-modal";
import CaptchaGuardWidget from "./captcha-guard-widget";

/**
 * 验证码弹窗（发帖场景 / 需要交互验证时使用）
 *
 * 通过 @args.model 拿到：
 *   - service: CaptchaGuardService
 *   - scene:   "post" | "login" | "signup"
 *   - config:  服务端下发的公开配置
 */
export default class CaptchaGuardModal extends Component {
  get service() {
    return this.args.model.service;
  }

  get provider() {
    return this.service?.provider || "arithmetic";
  }

  get settings() {
    return this.service?.providerSettings || {};
  }

  @action
  onToken(token) {
    this.service.resolveToken(token);
    this.args.closeModal?.();
  }

  @action
  cancel() {
    this.service.cancelToken();
    this.args.closeModal?.();
  }

  <template>
    <DModal
      @title={{i18n "captcha_guard.title"}}
      @closeModal={{this.cancel}}
    >
      <:body>
        <p class="captcha-guard-subtitle">
          {{i18n "captcha_guard.subtitle"}}
        </p>

        {{#if this.service.config}}
          <CaptchaGuardWidget
            @provider={{this.provider}}
            @settings={{this.settings}}
            @onToken={{this.onToken}}
            @onCancel={{this.cancel}}
          />
        {{else}}
          <div class="captcha-guard-error">
            {{i18n "captcha_guard.not_configured"}}
          </div>
        {{/if}}
      </:body>

      <:footer>
        <button
          type="button"
          class="btn btn-default captcha-guard-cancel"
          {{on "click" this.cancel}}
        >
          {{i18n "captcha_guard.cancel"}}
        </button>
      </:footer>
    </DModal>
  </template>
}

import Service from "@ember/service";
import { tracked } from "@glimmer/tracking";
import { ajax } from "discourse/lib/ajax";

/**
 * 验证码服务的共享状态
 *
 * 职责：
 *   1. 缓存服务端下发的公开配置（provider / 场景开关 / 免验证时长）
 *   2. 统一 requestToken(scene)，以 Promise 形式向调用方返回 token
 *   3. 供各 provider 组件回写 token
 *
 * 设计要点：token 只保存在内存（不写 localStorage），避免被持久化窃取。
 */
export default class CaptchaGuardService extends Service {
  @tracked config = null;
  @tracked enabled = false;

  #resolver = null;
  #rejecter = null;

  async loadConfig(force = false) {
    if (this.config && !force) {
      return this.config;
    }
    const data = await ajax("/captcha-guard/requirement.json");
    this.config = data.config;
    this.enabled = !!data.enabled;
    return this.config;
  }

  get provider() {
    return this.config?.provider || "arithmetic";
  }

  get providerSettings() {
    return this.config?.settings || {};
  }

  /**
   * 请求一次 token。成功返回字符串，用户取消返回 null。
   * @param {string} scene signup | login | post
   * @returns {Promise<string|null>}
   */
  requestToken(scene) {
    return new Promise((resolve, reject) => {
      this.#resolver = resolve;
      this.#rejecter = reject;
      // 由 modal 组件读取该标记决定是否渲染
      this.pendingScene = scene;
    });
  }

  resolveToken(token) {
    const resolve = this.#resolver;
    this.#clear();
    resolve?.(token);
  }

  cancelToken() {
    const resolve = this.#resolver;
    this.#clear();
    resolve?.(null);
  }

  failToken(error) {
    const reject = this.#rejecter;
    this.#clear();
    reject?.(error);
  }

  #clear() {
    this.#resolver = null;
    this.#rejecter = null;
    this.pendingScene = null;
  }

  get hasPending() {
    return !!this.#resolver;
  }
}

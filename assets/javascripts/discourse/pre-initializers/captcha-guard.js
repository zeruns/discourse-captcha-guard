import { withPluginApi } from "discourse/lib/plugin-api";

/**
 * pre-initializer：向 Post 模型的保存 payload 注入 captcha_guard_token 字段。
 *
 * 官方文档明确要求 addModelSaveProperty 必须在 pre-initializer 调用，
 * 以便在模型首次被查找前完成注册。
 *
 * 配合 Composer.serializeOnCreate（在 initializer 中调用）：
 *   composer.captcha_guard_token → createdPost.captcha_guard_token → POST /posts.json
 */
export default {
  name: "captcha-guard-pre-initializer",

  initialize(container) {
    const siteSettings = container.lookup("service:site-settings");
    if (!siteSettings.captcha_guard_enabled) {
      return;
    }

    withPluginApi((api) => {
      api.addModelSaveProperty("post", "captcha_guard_token", function () {
        return this.captcha_guard_token;
      });
    });
  },
};

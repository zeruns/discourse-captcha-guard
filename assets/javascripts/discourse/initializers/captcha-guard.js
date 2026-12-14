import { withPluginApi } from "discourse/lib/plugin-api";
import { ajax } from "discourse/lib/ajax";
import { getOwner } from "@ember/owner";
import { i18n } from "discourse-i18n";
import Composer from "discourse/models/composer";
import CaptchaGuardModal from "../components/captcha-guard-modal";

/**
 * 主初始化器
 *
 * 覆盖三类场景：
 *   1. 注册 —— 官方行为钩子 create-account（与 discourse-captcha 同款，稳妥）
 *   2. 密码登录 —— 没有现成钩子，包装 controller:login 的 localLogin
 *   3. 发帖/回帖 —— 包装 service:composer 的 save
 *
 * 统一流程：requestToken() 弹窗 → 拿到 token → 注册/登录走 stage 暂存，
 * 发帖走 payload 字段。服务端始终是最终裁决者。
 */
export default {
  name: "captcha-guard",

  initialize(container) {
    const siteSettings = container.lookup("service:site-settings");

    if (!siteSettings.captcha_guard_enabled) {
      return;
    }

    const captchaService = container.lookup("service:captcha-guard");
    const modal = container.lookup("service:modal");

    /** 弹窗取 token；用户取消返回 null */
    const requestToken = async (scene) => {
      const config = await captchaService.loadConfig();

      if (!config.configured) {
        // 未配置密钥时服务端按容灾策略处理，这里直接放行避免卡死用户
        // eslint-disable-next-line no-console
        console.warn("[captcha-guard] provider is not configured");
        return undefined;
      }

      const promise = captchaService.requestToken(scene);
      modal.show(CaptchaGuardModal, { model: { service: captchaService, scene } });
      return promise;
    };

    // 发帖 payload 需要携带该字段（与后端 plugin_permitted_create_params 对应）
    Composer.serializeOnCreate("captcha_guard_token");

    withPluginApi((api) => {
      /* ---------------- 1. 注册 ---------------- */
      api.registerBehaviorTransformer(
        "create-account",
        async ({ next, context }) => {
          // 邮箱验证码注册在前一步已经验过
          if (context?.codeLogin) {
            return next();
          }

          const token = await requestToken("signup");
          if (token === null) {
            return {
              success: false,
              message: i18n("captcha_guard.login_required"),
            };
          }

          if (token) {
            try {
              await ajax("/captcha-guard/stage.json", {
                type: "POST",
                data: { scene: "signup", token },
              });
            } catch {
              return {
                success: false,
                message: i18n("captcha_guard.not_configured"),
              };
            }
          }

          return next();
        }
      );

      /* ---------------- 2. 密码登录 ---------------- */
      api.modifyClass("controller:login", (Superclass) =>
        class extends Superclass {
          async localLogin() {
            const owner = getOwner(this);
            const service = owner.lookup("service:captcha-guard");

            try {
              const requirement = await ajax("/captcha-guard/requirement.json", {
                data: { login: this.loginName },
              });

              if (requirement?.enabled && requirement.login_required_now) {
                const token = await requestToken("login");

                if (token === null) {
                  this.flash = i18n("captcha_guard.login_required");
                  this.flashType = "error";
                  return;
                }

                if (token) {
                  try {
                    await ajax("/captcha-guard/stage.json", {
                      type: "POST",
                      data: { scene: "login", token },
                    });
                  } catch {
                    this.flash = i18n("captcha_guard.not_configured");
                    this.flashType = "error";
                    return;
                  }
                }
              }
            } catch {
              // 需求查询失败时继续原流程，由服务端做最终裁决
            }

            return super.localLogin();
          }
        }
      );

      /* ---------------- 3. 发帖 / 回帖 ---------------- */
      api.modifyClass("service:composer", (Superclass) =>
        class extends Superclass {
          async save(...args) {
            const action = this.model?.action;
            const isCreate =
              action === Composer.CREATE_TOPIC || action === Composer.REPLY;

            if (!isCreate) {
              return super.save(...args);
            }

            const owner = getOwner(this);
            const service = owner.lookup("service:captcha-guard");

            let required = false;
            try {
              const requirement = await ajax("/captcha-guard/requirement.json");
              required = !!requirement?.post_required_now;
            } catch {
              required = false;
            }

            if (required) {
              const token = await requestToken("post");

              if (token === null) {
                // 用户取消：中止保存
                return;
              }

              if (token) {
                this.model.set("captcha_guard_token", token);
              }
            }

            return super.save(...args);
          }
        }
      );
    });
  },
};

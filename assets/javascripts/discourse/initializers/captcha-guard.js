import { withPluginApi } from "discourse/lib/plugin-api";
import { ajax } from "discourse/lib/ajax";
import { i18n } from "discourse-i18n";
import Composer from "discourse/models/composer";
import CaptchaGuardModal from "../components/captcha-guard-modal";

/**
 * 主初始化器
 *
 * 覆盖全部验证入口：
 *   1. 邮箱验证码（启用 enable_local_logins_via_email 时注册的真正入口）
 *   2. 完整注册表单
 *   3. 密码登录
 *   4. 发帖 / 回帖
 *
 * 统一流程：requestToken() 弹窗 → token → 注册/登录走 stage 暂存，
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

    /** 弹窗取 token；用户取消返回 null，未配置返回 undefined */
    const requestToken = async (scene) => {
      let config;
      try {
        config = await captchaService.loadConfig();
      } catch {
        return undefined;
      }

      if (!config) {
        return undefined;
      }

      if (!config.configured) {
        // 未配置密钥时服务端按容灾策略处理，不打断用户
        // eslint-disable-next-line no-console
        console.warn("[captcha-guard] provider is not configured");
        return undefined;
      }

      const promise = captchaService.requestToken(scene);
      modal.show(CaptchaGuardModal, {
        model: { service: captchaService, scene },
      });
      return promise;
    };

    /** 暂存 token 到 server_session，供服务端在提交时读取 */
    const stageToken = (scene, token) =>
      ajax("/captcha-guard/stage.json", {
        type: "POST",
        data: { scene, token },
      });

    // 发帖 payload 需要携带该字段
    Composer.serializeOnCreate("captcha_guard_token");

    // 任一注册失败不应拖垮其他场景
    const guard = (label, fn) => {
      try {
        return fn();
      } catch (e) {
        // eslint-disable-next-line no-console
        console.error(`[captcha-guard] ${label} failed`, e);
        return undefined;
      }
    };

    withPluginApi((api) => {
      /* ============ 1. 邮箱验证码（注册真正的入口） ============ */
      guard("register request-login-code", () =>
        api.registerBehaviorTransformer(
          "request-login-code",
          async ({ next, context }) => {
            // 邀请与重发不重复验证：重发由服务端按邮箱通行证放行
            if (context?.isInvite || context?.resend) {
              return next();
            }

            let need = false;
            try {
              const config = await captchaService.loadConfig();
              need = !!config?.on_signup || config?.login_mode === "always";
            } catch {
              need = false;
            }

            if (!need) {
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
                await stageToken("signup", token);
              } catch {
                return {
                  success: false,
                  message: i18n("captcha_guard.not_configured"),
                };
              }
            }

            return next();
          }
        )
      );

      /* ============ 2. 完整注册表单 ============ */
      guard("register create-account", () =>
        api.registerBehaviorTransformer(
          "create-account",
          async ({ next, context }) => {
            // 邮箱验证码流程已在上一步验过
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
                await stageToken("signup", token);
              } catch {
                return {
                  success: false,
                  message: i18n("captcha_guard.not_configured"),
                };
              }
            }

            return next();
          }
        )
      );

      /* ============ 3. 密码登录 ============ */
      guard("patch controller:login", () =>
        api.modifyClass("controller:login", (Superclass) =>
          class extends Superclass {
            async localLogin() {
              try {
                const requirement = await ajax(
                  "/captcha-guard/requirement.json",
                  { data: { login: this.loginName } }
                );

                if (requirement?.enabled && requirement.login_required_now) {
                  const token = await requestToken("login");

                  if (token === null) {
                    this.flash = i18n("captcha_guard.login_required");
                    this.flashType = "error";
                    return;
                  }

                  if (token) {
                    await stageToken("login", token);
                  }
                }
              } catch {
                // 需求查询失败时继续原流程，由服务端最终裁决
              }

              return super.localLogin();
            }
          }
        )
      );

      /* ============ 4. 发帖 / 回帖 ============ */
      guard("patch service:composer", () =>
        api.modifyClass("service:composer", (Superclass) =>
          class extends Superclass {
            async save(...args) {
              const action = this.model?.action;
              const isCreate =
                action === Composer.CREATE_TOPIC ||
                action === Composer.REPLY;

              if (!isCreate) {
                return super.save(...args);
              }

              let required = false;
              try {
                const requirement = await ajax(
                  "/captcha-guard/requirement.json"
                );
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
        )
      );
    });
  },
};

# frozen_string_literal: true

# 统一校验入口
#
# 【容灾策略】严格区分三种结果：
#   - :success  → 放行
#   - :failed   → 拦截（厂商明确判定不通过，或 token 缺失/过期/重放）
#   - :transient→ 取决于 SiteSetting.captcha_guard_fail_open
#                 true  = 放行（避免第三方故障导致全站无法登录/发帖）
#                 false = 拦截（更严格，但第三方抖动会直接中断业务）
#
# ⚠️ 注意：未配置密钥（not_configured）也走 transient 分支，
#    避免管理员开启插件但忘配密钥时把所有人挡在门外。
module ::DiscourseCaptchaGuard
  module Verifier
    class << self
      def provider_instance(name = Requirement.provider)
        case name.to_s
        when "arithmetic" then Providers::Arithmetic.new
        when "turnstile" then Providers::Turnstile.new
        when "aliyun" then Providers::Aliyun.new
        when "tencent" then Providers::Tencent.new
        else Providers::Arithmetic.new
        end
      end

      # @return [Providers::Result]
      def verify(token, scene:, ip: nil, provider: nil)
        inst = provider ? provider_instance(provider) : provider_instance
        inst.verify(token, scene: scene, ip: ip)
      end

      # 业务层判定：把 Result 收敛成 :ok / :blocked
      def decision(token, scene:, ip: nil)
        result = verify(token, scene: scene, ip: ip)

        case result.status
        when :success
          :ok
        when :failed
          Rails.logger.info(
            "[captcha-guard] blocked scene=#{scene} provider=#{Requirement.provider} code=#{result.code}",
          )
          :blocked
        else
          if SiteSetting.captcha_guard_fail_open
            Rails.logger.warn(
              "[captcha-guard] fail-open scene=#{scene} provider=#{Requirement.provider} code=#{result.code}",
            )
            :ok
          else
            Rails.logger.warn(
              "[captcha-guard] fail-closed scene=#{scene} provider=#{Requirement.provider} code=#{result.code}",
            )
            :blocked
          end
        end
      end

      # 前端可用的公开配置（不含任何 secret）
      def client_config
        inst = provider_instance
        {
          "provider" => inst.name,
          "configured" => inst.configured?,
          "always_challenge" => SiteSetting.captcha_guard_always_challenge,
          "pass_ttl_minutes" => SiteSetting.captcha_guard_pass_ttl_minutes.to_i,
          "on_signup" => SiteSetting.captcha_guard_on_signup,
          "on_first_post" => SiteSetting.captcha_guard_on_first_post,
          "on_every_post" => SiteSetting.captcha_guard_on_every_post,
          "on_pm" => SiteSetting.captcha_guard_on_pm,
          "login_mode" => SiteSetting.captcha_guard_login_mode,
          "settings" => inst.client_config,
        }
      end
    end
  end
end

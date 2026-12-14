# frozen_string_literal: true

# 控制器共享逻辑：staged token 的存取 + 场景校验
module ::DiscourseCaptchaGuard
  module ControllerSupport
    STAGED_TTL = 10.minutes

    def captcha_guard_stage_key(scene)
      "captcha_guard_token_#{scene}"
    end

    # 取出并消费 staged token（一次性）
    def captcha_guard_take_staged_token(scene)
      key = captcha_guard_stage_key(scene)
      value = server_session[key]
      server_session.delete(key) if value.present?
      value
    end

    def captcha_guard_client_ip
      request.remote_ip
    end

    # 校验并返回 nil（通过）或错误 key（拦截）
    def captcha_guard_check(scene, token)
      decision =
        Verifier.decision(token, scene: scene, ip: captcha_guard_client_ip)
      return nil if decision == :ok

      :captcha_guard_verification_failed
    end

    # 通过后写入短期免验证通行证（发帖场景用）
    def captcha_guard_grant_pass!(user, scene)
      TokenStore.pass!(user&.id, scene, SiteSetting.captcha_guard_pass_ttl_minutes)
    end
  end
end

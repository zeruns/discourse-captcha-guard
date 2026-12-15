# frozen_string_literal: true

# 管理后台「问题检查」：所选验证码提供商的凭据是否齐全
#
# 作用：配置错误（例如填错密钥）会因 fail_open 被静默放行，
# 光看日志很难发现。此检查把它暴露到后台，避免验证码"形同虚设"却无人察觉。
class ProblemCheck::CaptchaGuardConfiguration < ProblemCheck
  self.priority = "high"

  def call
    return no_problem unless SiteSetting.captcha_guard_enabled

    provider = ::DiscourseCaptchaGuard::Requirement.provider
    instance = ::DiscourseCaptchaGuard::Verifier.provider_instance(provider)

    return problem unless instance.configured?

    no_problem
  end
end

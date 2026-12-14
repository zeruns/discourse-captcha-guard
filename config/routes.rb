# frozen_string_literal: true

require_relative "../lib/discourse_captcha_guard/engine"

Discourse::Application.routes.draw { mount ::DiscourseCaptchaGuard::Engine, at: "/captcha-guard" }

::DiscourseCaptchaGuard::Engine.routes.draw do
  defaults format: :json do
    # 出题（算式图片）
    get "/challenge" => "captcha#challenge"

    # 校验算式答案，成功后返回一次性通行 token
    post "/arithmetic/verify" => "captcha#verify_arithmetic"

    # 把厂商 token 暂存进 server_session（注册/登录用，避免 token 出现在表单与日志）
    post "/stage" => "captcha#stage"

    # 查询某场景当前是否需要验证（仅返回策略，不含密钥）
    get "/requirement" => "captcha#requirement"
  end
end

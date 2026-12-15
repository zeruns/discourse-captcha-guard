# frozen_string_literal: true

# name: discourse-captcha-guard
# about: 场景化人机验证守卫。支持算式图片验证码、Cloudflare Turnstile、阿里云验证码 2.0、
#        腾讯云验证码；可分别控制注册、登录、首次发帖、每次发帖、私信是否需要验证。
# version: 1.0.2
# authors: zeruns
# url: https://github.com/zeruns/discourse-captcha-guard
# required_version: 3.4.0

# 显式声明标准库依赖（Ruby 3.4+ 部分库不再是默认 gem）
require "base64"
require "cgi"
require "digest"
require "json"
require "net/http"
require "openssl"
require "securerandom"

enabled_site_setting :captcha_guard_enabled

register_asset "stylesheets/common/captcha-guard.scss"

module ::DiscourseCaptchaGuard
  PLUGIN_NAME = "discourse-captcha-guard"

  # 场景常量（服务端与前端共用同一套字符串）
  SCENE_SIGNUP = "signup"
  SCENE_LOGIN = "login"
  SCENE_POST = "post"
end

# Engine 必须最先加载：它为 app/controllers 提供 Zeitwerk 命名空间
require_relative "lib/discourse_captcha_guard/engine"
require_relative "lib/discourse_captcha_guard/token_store"
require_relative "lib/discourse_captcha_guard/signatures/aliyun_rpc"
require_relative "lib/discourse_captcha_guard/signatures/tencent_tc3"
require_relative "lib/discourse_captcha_guard/providers/base"
require_relative "lib/discourse_captcha_guard/providers/arithmetic"
require_relative "lib/discourse_captcha_guard/providers/turnstile"
require_relative "lib/discourse_captcha_guard/providers/aliyun"
require_relative "lib/discourse_captcha_guard/providers/tencent"
require_relative "lib/discourse_captcha_guard/requirement"
require_relative "lib/discourse_captcha_guard/verifier"
require_relative "lib/discourse_captcha_guard/controller_support"
require_relative "lib/discourse_captcha_guard/extensions/users_controller"
require_relative "lib/discourse_captcha_guard/extensions/session_controller"
require_relative "lib/discourse_captcha_guard/extensions/posts_controller"

after_initialize do
  # 让 PostsController#create 接受插件自定义参数（官方扩展点）
  Post.plugin_permitted_create_params["captcha_guard_token"] = {
    plugin: self,
    type: :string,
  }

  # 管理后台「问题检查」：所选提供商凭据缺失时告警
  require_relative "app/services/problem_check/captcha_guard_configuration"
  register_problem_check ProblemCheck::CaptchaGuardConfiguration

  reloadable_patch do |_plugin|
    ::UsersController.prepend(::DiscourseCaptchaGuard::Extensions::UsersController)
    ::SessionController.prepend(::DiscourseCaptchaGuard::Extensions::SessionController)
    ::PostsController.prepend(::DiscourseCaptchaGuard::Extensions::PostsController)
  end
end

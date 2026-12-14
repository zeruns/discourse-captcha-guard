# frozen_string_literal: true

module ::DiscourseCaptchaGuard
  module Extensions
    # 登录场景
    #
    # 两个挂载点：
    #   1. #create —— 在密码校验之前判断是否需要验证码；
    #      注意：缺 token 时不能透露"密码是否正确的信息"，统一返回验证码错误。
    #   2. #invalid_credentials —— 密码错误时累加失败计数，
    #      供 after_failures 策略使用（Discourse 没有 login_failed 事件）。
    module SessionController
      include ::DiscourseCaptchaGuard::ControllerSupport

      def create
        return super if is_api?

        if Requirement.needed_for_login?(params[:login])
          token =
            captcha_guard_take_staged_token(SCENE_LOGIN) ||
              params[:captcha_guard_token]
          if captcha_guard_check(SCENE_LOGIN, token)
            return render json: {
                            error: I18n.t("captcha_guard.verification_failed"),
                            captcha_required: true,
                          }
          end
        end

        super
      end

      def invalid_credentials
        login = params[:login]
        ::DiscourseCaptchaGuard::TokenStore.bump_login_failure(login) if login.present?
        super
      end

      private :invalid_credentials
    end
  end
end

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

      # 邮箱验证码流程：在发送验证码邮件之前校验。
      # 好处：既拦住机器人注册，也防止被当作邮件轰炸的放大器。
      # 重发（resend）时用邮箱维度的通行证复用已通过的验证。
      def create_login_code
        return super if is_api?
        # 邀请链接自带信任凭证（核心会校验邀请码有效性），不再叠加验证码
        return super if params[:invite_key].present?

        signup = params[:signup].to_s == "true"
        email = params[:email].to_s

        if Requirement.needed_for_login_code?(signup: signup, email: email)
          unless ::DiscourseCaptchaGuard::TokenStore.login_code_passed?(email)
            token =
              captcha_guard_take_staged_token(SCENE_SIGNUP) ||
                params[:captcha_guard_token]

            if captcha_guard_check(SCENE_SIGNUP, token)
              return render json: {
                              error: I18n.t("captcha_guard.verification_failed"),
                              captcha_required: true,
                            }
            end

            # 通过后签发短期通行证，使"重新发送验证码"无需重复验证
            ::DiscourseCaptchaGuard::TokenStore.pass_login_code!(
              email,
              SiteSetting.captcha_guard_pass_ttl_minutes,
            )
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

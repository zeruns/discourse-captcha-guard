# frozen_string_literal: true

module ::DiscourseCaptchaGuard
  module Extensions
    # 注册场景：在 UsersController#create 之前校验
    module UsersController
      include ::DiscourseCaptchaGuard::ControllerSupport

      def create
        return super if is_api?

        if Requirement.needed_for_signup?
          token =
            captcha_guard_take_staged_token(SCENE_SIGNUP) ||
              params[:captcha_guard_token]
          if (error = captcha_guard_check(SCENE_SIGNUP, token))
            return fail_with(error)
          end
        end

        super
      end
    end
  end
end

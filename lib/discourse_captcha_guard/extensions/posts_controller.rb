# frozen_string_literal: true

module ::DiscourseCaptchaGuard
  module Extensions
    # 发帖场景（新主题 + 回帖共用 PostsController#create）
    #
    # 【为何在控制器层校验】
    #   PostCreator 的 :before_create_post 钩子拿不到干净的"参数"，且
    #   NewPostManager 会在入审核队列前分流；在控制器层拦截能返回最清晰的错误，
    #   同时保证"发帖进入审核队列"这条路径也被验证过。
    #
    # 【校验时机】在任何写库动作之前，避免垃圾帖先落库再被删。
    module PostsController
      include ::DiscourseCaptchaGuard::ControllerSupport

      def create
        return super if is_api?

        user = current_user
        if user.present? && Requirement.needed_for_post?(user)
          token = params[:captcha_guard_token]
          if captcha_guard_check(SCENE_POST, token)
            return render_json_error(
                     I18n.t("captcha_guard.verification_failed"),
                     status: 403,
                   )
          end

          # 通过后写入短期通行证，避免连续发帖反复验证
          captcha_guard_grant_pass!(user, SCENE_POST)
        end

        super
      end
    end
  end
end

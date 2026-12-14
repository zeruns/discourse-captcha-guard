# frozen_string_literal: true

module ::DiscourseCaptchaGuard
  class CaptchaController < ::ApplicationController
    requires_plugin ::DiscourseCaptchaGuard::PLUGIN_NAME

    # 验证码端点不要求登录（注册/登录本身就需要它），且不走登录重定向
    skip_before_action :redirect_to_login_if_required
    before_action :ensure_enabled

    # 出题：返回 { id, data_uri }
    def challenge
      # 限流：同一 IP 每分钟最多取 30 次题目（防刷题/撞库式爆破）
      begin
        RateLimiter.new(
          nil,
          "captcha-guard-challenge-#{request.remote_ip}",
          30,
          60,
        ).performed!
      rescue RateLimiter::LimitExceeded
        return render json: { error: I18n.t("captcha_guard.rate_limited") }, status: 429
      end

      provider = Verifier.provider_instance
      unless provider.respond_to?(:generate)
        return render json: { error: I18n.t("captcha_guard.not_supported") }, status: 400
      end

      render json: provider.generate(ip: request.remote_ip)
    end

    # 校验算式答案，成功返回一次性 proof token
    def verify_arithmetic
      provider = Verifier.provider_instance
      unless provider.is_a?(Providers::Arithmetic)
        return render json: { error: I18n.t("captcha_guard.not_supported") }, status: 400
      end

      result =
        provider.check_answer(
          id: params[:id].to_s,
          answer: params[:answer].to_s,
          ip: request.remote_ip,
        )

      if result[:ok]
        render json: { ok: true, token: result[:token] }
      else
        key =
          if result[:reason] == :expired
            "captcha_guard.challenge_expired"
          else
            "captcha_guard.answer_wrong"
          end
        render json: { ok: false, error: I18n.t(key) }, status: 422
      end
    end

    # 暂存厂商 token（注册/登录用，避免 token 出现在表单与日志）
    def stage
      scene = params[:scene].to_s
      unless [SCENE_SIGNUP, SCENE_LOGIN].include?(scene)
        return render json: { error: "invalid scene" }, status: 400
      end

      token = params[:token].to_s
      return render json: { error: "missing token" }, status: 400 if token.blank?

      server_session.set(
        "captcha_guard_token_#{scene}",
        token,
        expires: 10.minutes,
      )
      render json: { success: "OK" }
    end

    # 前端查询某场景当前是否需要验证（仅返回策略，不含任何密钥）
    def requirement
      user = current_user
      render json: {
        enabled: Requirement.enabled?,
        config: Verifier.client_config,
        login_required_now: Requirement.needed_for_login?(params[:login].presence),
        post_required_now: user.present? ? Requirement.needed_for_post?(user) : true,
        exempt: Requirement.exempt?(user),
      }
    end

    private

    def ensure_enabled
      raise Discourse::NotFound unless Requirement.enabled?
    end
  end
end

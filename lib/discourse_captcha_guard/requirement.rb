# frozen_string_literal: true

# 场景需求判定：是否需要验证码、是否豁免
#
# 【设计原则】
#   1. 所有判定集中在此，服务端是唯一权威；前端只做 UX 提示；
#   2. 判定失败/异常一律"不需要验证"以外的路径必须显式处理（见 Verifier 的容灾）；
#   3. 豁免规则优先级高于场景开关（staff / 信任等级 / 群组 / API）。
module ::DiscourseCaptchaGuard
  module Requirement
    PROVIDERS = %w[arithmetic turnstile aliyun tencent].freeze

    class << self
      def enabled?
        SiteSetting.captcha_guard_enabled
      end

      def provider
        p = SiteSetting.captcha_guard_provider.to_s
        PROVIDERS.include?(p) ? p : "arithmetic"
      end

      # 官方 discourse-captcha 启用时，注册/登录让位给它，避免页面上出现两个验证码
      def yield_to_official?
        return false unless SiteSetting.captcha_guard_yield_to_official
        defined?(SiteSetting.discourse_captcha_enabled) &&
          SiteSetting.discourse_captcha_enabled &&
          SiteSetting.discourse_captcha_provider.to_s != "none"
      end

      # ---------- 豁免 ----------
      def exempt?(user)
        return true if user.blank?
        return true if user.staff?
        return true if user.id == Discourse::SYSTEM_USER_ID

        tl = SiteSetting.captcha_guard_trust_level_exempt.to_i
        return true if tl.positive? && user.trust_level.to_i >= tl

        groups = SiteSetting.captcha_guard_exempt_groups
        if groups.present? && user.groups.where(name: Array(groups)).exists?
          return true
        end

        false
      end

      # ---------- 注册 ----------
      def needed_for_signup?
        return false unless enabled?
        return false unless SiteSetting.captcha_guard_on_signup
        return false if yield_to_official?
        true
      end

      # ---------- 登录 ----------
      def needed_for_login?(login = nil)
        return false unless enabled?
        return false if yield_to_official?

        case SiteSetting.captcha_guard_login_mode.to_s
        when "always"
          true
        when "after_failures"
          return false if login.blank?
          failures = TokenStore.login_failures(login)
          failures >= SiteSetting.captcha_guard_login_fail_threshold.to_i
        else
          false
        end
      end

      # ---------- 邮箱验证码（注册/登录的邮箱步骤） ----------
      # 该入口同时用于「注册」和「邮箱验证码登录」，需按 signup 参数区分：
      #   signup=true  → 按注册场景策略
      #   signup=false → 按登录场景策略
      def needed_for_login_code?(signup:, email: nil)
        return false unless enabled?
        if signup
          needed_for_signup?
        else
          needed_for_login?(email)
        end
      end

      # ---------- 发帖 ----------
      # @param user [User]
      # @param opts [Hash] PostCreator 选项（用于识别私信）
      def needed_for_post?(user, opts = {})
        return false unless enabled?
        return true if user.blank? # 理论上不会发生；保守要求验证
        return false if exempt?(user)

        # 短期免验证通行
        return false if TokenStore.passed?(user.id, SCENE_POST)

        pm = opts[:archetype].to_s == Archetype.private_message ||
             opts["archetype"].to_s == Archetype.private_message
        return false if pm && !SiteSetting.captcha_guard_on_pm

        every = SiteSetting.captcha_guard_on_every_post
        first = SiteSetting.captcha_guard_on_first_post && user.post_count.to_i.zero?

        every || first
      end
    end
  end
end

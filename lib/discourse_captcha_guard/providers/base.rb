# frozen_string_literal: true

# Provider 基类与统一结果类型
#
# 【结果三分法】这是容灾策略的基础，必须严格区分：
#   :success   验证通过
#   :failed    厂商明确判定为不通过（业务拦截）—— 必须拦
#   :transient 调用层面异常（超时/5xx/网络）—— 由 captcha_guard_fail_open 决定
#   把 :failed 与 :transient 混为一谈，会导致"厂商挂了就放行"或"厂商挂了就全站无法登录"。
module ::DiscourseCaptchaGuard
  module Providers
    class Result
      attr_reader :status, :code, :detail

      def initialize(status:, code: nil, detail: nil)
        @status = status
        @code = code
        @detail = detail
      end

      def success?
        status == :success
      end

      def failed?
        status == :failed
      end

      def transient?
        status == :transient
      end

      def self.success
        new(status: :success)
      end

      def self.failed(code: nil, detail: nil)
        new(status: :failed, code: code, detail: detail)
      end

      def self.transient(code: nil, detail: nil)
        new(status: :transient, code: code, detail: detail)
      end

      def to_s
        "Result(#{status}#{code ? " #{code}" : ""})"
      end
    end

    class Base
      def name
        raise NotImplementedError
      end

      # 密钥是否齐全（不齐则视为未配置，前端不渲染、服务端按容灾策略处理）
      def configured?
        raise NotImplementedError
      end

      # @param token [String] 客户端提交的凭据
      # @param scene [String] 场景
      # @param ip [String]
      # @return [Result]
      def verify(token, scene:, ip: nil)
        raise NotImplementedError
      end

      # 下发给前端的公开配置（绝不含 secret）
      def client_config
        {}
      end

      protected

      def log_warn(message)
        Rails.logger.warn("[captcha-guard] #{message}")
      end
    end
  end
end

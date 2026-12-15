# frozen_string_literal: true

# 腾讯云验证码
#
# 客户端：加载 TCaptcha.js，用 CaptchaAppId 初始化，回调返回 { ticket, randstr }。
# 服务端：调用 DescribeCaptchaResult（TC3-HMAC-SHA256 签名）。
#
# token 格式：JSON 字符串 {"ticket":"...","randstr":"..."}
#
# 支持的验证方式（由腾讯云控制台配置）：滑动拼图、文字点选、图形点选、
# 无感验证、智能免验证、语音验证。
#
# CaptchaCode 含义（官方文档）：
#   1=通过 7=Randstr不匹配 8=Ticket过期(5分钟) 9=Ticket重复 15=解密失败
#   16=AppId不匹配 21=票据校验异常 100=参数错误
# EvilLevel（无感验证）：0=无恶意 100=有恶意
module ::DiscourseCaptchaGuard
  module Providers
    class Tencent < Base
      ACTION = "DescribeCaptchaResult"
      CAPTCHA_TYPE = 9

      def name
        "tencent"
      end

      def configured?
        SiteSetting.captcha_guard_tencent_captcha_app_id.present? &&
          SiteSetting.captcha_guard_tencent_app_secret_key.present? &&
          SiteSetting.captcha_guard_tencent_secret_id.present? &&
          SiteSetting.captcha_guard_tencent_secret_key.present?
      end

      def verify(token, scene: nil, ip: nil)
        return Result.failed(code: "missing_token") if token.blank?
        return Result.transient(code: "not_configured") unless configured?

        pair =
          begin
            token.is_a?(Hash) ? token : JSON.parse(token.to_s)
          rescue JSON::ParserError
            return Result.failed(code: "bad_token")
          end

        ticket = pair["ticket"].to_s
        randstr = pair["randstr"].to_s
        return Result.failed(code: "missing_ticket") if ticket.blank? || randstr.blank?

        # 容灾票据：前端因网络问题自动降级生成，按 transient 交给容灾策略
        if ticket.start_with?("trerror")
          return Result.transient(code: "disaster_recovery_ticket")
        end

        return Result.failed(code: "token_reused") unless TokenStore.claim_token(ticket)

        payload = {
          "CaptchaAppId" => SiteSetting.captcha_guard_tencent_captcha_app_id.to_i,
          "CaptchaType" => CAPTCHA_TYPE,
          "Ticket" => ticket,
          "Randstr" => randstr,
          "UserIp" => ip.presence || "127.0.0.1",
          "AppSecretKey" => SiteSetting.captcha_guard_tencent_app_secret_key,
          "NeedGetCaptchaTime" => 1,
        }

        code, body =
          Signatures::TencentTc3.call(
            action: ACTION,
            secret_id: SiteSetting.captcha_guard_tencent_secret_id,
            secret_key: SiteSetting.captcha_guard_tencent_secret_key,
            payload: payload,
          )

        return Result.transient(code: "http_#{code}") if code >= 500

        response = body["Response"] || {}

        # 账户/权限类错误（未开通套餐、欠费、密钥错误、鉴权失败）不是"用户验证不通过"，
        # 而是配置问题。必须按 transient 交给容灾策略处理，
        # 否则会把所有正常用户判为验证失败而拦死。
        if (error = response["Error"]).present?
          return Result.transient(code: error["Code"].presence || "api_error")
        end

        captcha_code = response["CaptchaCode"].to_i
        evil_level = response["EvilLevel"].to_i

        if captcha_code == 1
          # 无感验证模式下用 EvilLevel 判定风险
          if evil_level >= 100
            Result.failed(code: "evil_level_100")
          else
            Result.success
          end
        else
          Result.failed(code: "captcha_code_#{captcha_code}")
        end
      rescue Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED, SocketError => e
        log_warn("tencent transient: #{e.class}")
        Result.transient(code: "network")
      rescue StandardError => e
        log_warn("tencent error: #{e.class} #{e.message}")
        Result.transient(code: "exception")
      end

      def client_config
        {
          "captcha_app_id" => SiteSetting.captcha_guard_tencent_captcha_app_id,
        }
      end
    end
  end
end

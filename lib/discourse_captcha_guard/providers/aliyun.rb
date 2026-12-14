# frozen_string_literal: true

# 阿里云验证码 2.0
#
# 客户端：加载 AliyunCaptcha.js，用 prefix（身份标）+ SceneId 初始化，
#         验证通过后拿到 captchaVerifyParam（JSON 字符串）作为 token 提交。
# 服务端：调用 VerifyIntelligentCaptcha（RPC 风格，HMAC-SHA1 签名）。
#
# 支持场景：
#   - 无痕验证：用户无风险直接通过；有风险自动触发二次验证（滑块/拼图等）
#   - 拼图 / 一点即过 / 图像复原：由控制台场景配置决定
#
# 注意：captcha_guard_always_challenge 开启时，若厂商返回"免验证通过"，
# 仍会强制要求交互（由前端控制，服务端只能校验最终结果）。
module ::DiscourseCaptchaGuard
  module Providers
    class Aliyun < Base
      ACTION = "VerifyIntelligentCaptcha"
      API_VERSION = "2023-03-05"

      ENDPOINTS = {
        "cn" => "captcha.cn-shanghai.aliyuncs.com",
        "sgp" => "captcha.ap-southeast-1.aliyuncs.com",
      }.freeze

      def name
        "aliyun"
      end

      def configured?
        SiteSetting.captcha_guard_aliyun_prefix.present? &&
          SiteSetting.captcha_guard_aliyun_scene_id.present? &&
          SiteSetting.captcha_guard_aliyun_access_key_id.present? &&
          SiteSetting.captcha_guard_aliyun_access_key_secret.present?
      end

      def verify(token, scene: nil, ip: nil)
        return Result.failed(code: "missing_token") if token.blank?
        return Result.transient(code: "not_configured") unless configured?

        # 防重放
        return Result.failed(code: "token_reused") unless TokenStore.claim_token(token)

        region = SiteSetting.captcha_guard_aliyun_region.to_s
        endpoint = ENDPOINTS[region] || ENDPOINTS["cn"]

        code, body =
          Signatures::AliyunRpc.call(
            endpoint: endpoint,
            action: ACTION,
            version: API_VERSION,
            region: region == "sgp" ? "ap-southeast-1" : "cn-shanghai",
            access_key_id: SiteSetting.captcha_guard_aliyun_access_key_id,
            access_key_secret: SiteSetting.captcha_guard_aliyun_access_key_secret,
            params: {
              "SceneId" => SiteSetting.captcha_guard_aliyun_scene_id,
              "CaptchaVerifyParam" => token,
            },
          )

        # 5xx / 网络层 → 容灾；4xx 属配置问题，也按 transient 处理（避免全站无法登录）
        return Result.transient(code: "http_#{code}") if code >= 400

        result = body["Result"] || {}
        verify_result = result["VerifyResult"]

        if verify_result == true
          Result.success
        elsif verify_result == false
          Result.failed(code: result["VerifyCode"].presence || "verify_failed")
        else
          # 返回结构异常（例如鉴权失败 InvalidAccessKeyId）
          Result.transient(code: body["Code"].presence || "unexpected_response")
        end
      rescue Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED, SocketError => e
        log_warn("aliyun transient: #{e.class}")
        Result.transient(code: "network")
      rescue StandardError => e
        log_warn("aliyun error: #{e.class} #{e.message}")
        Result.transient(code: "exception")
      end

      def client_config
        {
          "prefix" => SiteSetting.captcha_guard_aliyun_prefix,
          "region" => SiteSetting.captcha_guard_aliyun_region,
          "scene_id" => SiteSetting.captcha_guard_aliyun_scene_id,
          "scene_id_quick" => SiteSetting.captcha_guard_aliyun_scene_id_quick.presence,
        }
      end
    end
  end
end

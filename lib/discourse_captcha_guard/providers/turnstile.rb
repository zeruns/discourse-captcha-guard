# frozen_string_literal: true

# Cloudflare Turnstile
#
# 服务端校验：POST https://challenges.cloudflare.com/turnstile/v0/siteverify
# 参数：secret（必填）、response（必填）、remoteip（可选）
# Token 有效期 300 秒且单次使用（重复提交返回 timeout-or-duplicate）。
module ::DiscourseCaptchaGuard
  module Providers
    class Turnstile < Base
      VERIFY_URL = "https://challenges.cloudflare.com/turnstile/v0/siteverify"

      def name
        "turnstile"
      end

      def configured?
        SiteSetting.captcha_guard_turnstile_site_key.present? &&
          SiteSetting.captcha_guard_turnstile_secret_key.present?
      end

      def verify(token, scene: nil, ip: nil)
        return Result.failed(code: "missing_token") if token.blank?
        return Result.transient(code: "not_configured") unless configured?

        # 防重放：同一 token 只允许使用一次
        return Result.failed(code: "token_reused") unless TokenStore.claim_token(token)

        uri = URI(VERIFY_URL)
        params = {
          "secret" => SiteSetting.captcha_guard_turnstile_secret_key,
          "response" => token,
        }
        params["remoteip"] = ip if ip.present?

        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = true
        http.open_timeout = 8
        http.read_timeout = 10

        req = Net::HTTP::Post.new(uri.request_uri)
        req.set_form_data(params)
        res = http.request(req)

        return Result.transient(code: "http_#{res.code}") if res.code.to_i >= 500

        body =
          begin
            JSON.parse(res.body.to_s)
          rescue JSON::ParserError
            return Result.transient(code: "bad_json")
          end

        if body["success"] == true
          Result.success
        else
          Result.failed(code: Array(body["error-codes"]).join(",").presence || "verify_failed")
        end
      rescue Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED, SocketError => e
        log_warn("turnstile transient: #{e.class}")
        Result.transient(code: "network")
      rescue StandardError => e
        log_warn("turnstile error: #{e.class} #{e.message}")
        Result.transient(code: "exception")
      end

      def client_config
        {
          "site_key" => SiteSetting.captcha_guard_turnstile_site_key,
          "mode" => SiteSetting.captcha_guard_turnstile_mode,
        }
      end
    end
  end
end

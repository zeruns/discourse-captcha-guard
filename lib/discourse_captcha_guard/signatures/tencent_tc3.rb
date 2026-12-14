# frozen_string_literal: true

# 腾讯云 API 3.0 签名（TC3-HMAC-SHA256）
#
# 用于调用验证码的 DescribeCaptchaResult 接口。
# 不引入官方 SDK，仅用 Ruby 标准库实现。
#
# 注意：这里用的是腾讯云 API 密钥（SecretId / SecretKey），
# 与验证码应用自身的 CaptchaAppId / AppSecretKey 是两套不同的凭据。
module ::DiscourseCaptchaGuard
  module Signatures
    module TencentTc3
      ALGORITHM = "TC3-HMAC-SHA256"
      SERVICE = "captcha"
      HOST = "captcha.tencentcloudapi.com"
      API_VERSION = "2019-07-22"
      CONTENT_TYPE = "application/json; charset=utf-8"

      class << self
        # 返回 [http_code, parsed_hash]
        def call(action:, secret_id:, secret_key:, payload:, timeout: 10)
          now = Time.now.to_i
          date = Time.at(now).utc.strftime("%Y-%m-%d")

          body = JSON.generate(payload)
          hashed_payload = Digest::SHA256.hexdigest(body)

          canonical_headers = "content-type:#{CONTENT_TYPE}\nhost:#{HOST}\n"
          signed_headers = "content-type;host"
          canonical_request =
            "POST\n/\n\n#{canonical_headers}\n#{signed_headers}\n#{hashed_payload}"

          credential_scope = "#{date}/#{SERVICE}/tc3_request"
          string_to_sign =
            "#{ALGORITHM}\n#{now}\n#{credential_scope}\n" \
              "#{Digest::SHA256.hexdigest(canonical_request)}"

          secret_date = hmac_sha256("TC3#{secret_key}", date)
          secret_service = hmac_sha256(secret_date, SERVICE)
          secret_signing = hmac_sha256(secret_service, "tc3_request")
          signature = OpenSSL::HMAC.hexdigest("sha256", secret_signing, string_to_sign)

          authorization =
            "#{ALGORITHM} Credential=#{secret_id}/#{credential_scope}, " \
              "SignedHeaders=#{signed_headers}, Signature=#{signature}"

          uri = URI("https://#{HOST}/")
          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = true
          http.open_timeout = timeout
          http.read_timeout = timeout

          req = Net::HTTP::Post.new(uri.path.presence || "/")
          req["Content-Type"] = CONTENT_TYPE
          req["Host"] = HOST
          req["X-TC-Action"] = action
          req["X-TC-Version"] = API_VERSION
          req["X-TC-Timestamp"] = now.to_s
          req["X-TC-Region"] = ""
          req["Authorization"] = authorization
          req.body = body

          res = http.request(req)
          parsed =
            begin
              JSON.parse(res.body.to_s)
            rescue JSON::ParserError
              {}
            end
          [res.code.to_i, parsed]
        end

        private

        def hmac_sha256(key, data)
          OpenSSL::HMAC.digest("sha256", key, data)
        end
      end
    end
  end
end

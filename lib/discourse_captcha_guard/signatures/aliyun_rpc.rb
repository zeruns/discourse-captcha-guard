# frozen_string_literal: true

# 阿里云 OpenAPI RPC 风格签名（HMAC-SHA1）
#
# 用于调用验证码 2.0 的 VerifyIntelligentCaptcha 接口。
# 不引入官方 SDK（避免给 Discourse 增加 gem 依赖），仅用 Ruby 标准库实现。
#
# 参考：阿里云 OpenAPI 签名机制 V1.0（RPC 风格）
module ::DiscourseCaptchaGuard
  module Signatures
    module AliyunRpc
      ALGORITHM = "HMAC-SHA1"
      SIGNATURE_VERSION = "1.0"

      class << self
        # 返回 [http_code, parsed_hash]
        def call(endpoint:, action:, version:, region:, access_key_id:, access_key_secret:,
                 params: {}, timeout: 10)
          common = {
            "AccessKeyId" => access_key_id,
            "Action" => action,
            "Format" => "JSON",
            "RegionId" => region,
            "SignatureMethod" => ALGORITHM,
            "SignatureNonce" => SecureRandom.uuid,
            "SignatureVersion" => SIGNATURE_VERSION,
            "Timestamp" => Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "Version" => version,
          }
          all = common.merge(params.transform_keys(&:to_s))

          canonical = all.sort.map { |k, v| "#{pct(k)}=#{pct(v)}" }.join("&")
          string_to_sign = "POST&%2F&#{pct(canonical)}"
          signature =
            Base64.strict_encode64(
              OpenSSL::HMAC.digest("sha1", "#{access_key_secret}&", string_to_sign),
            )

          body =
            all
              .merge("Signature" => signature)
              .map { |k, v| "#{pct(k)}=#{pct(v)}" }
              .join("&")

          uri = URI("https://#{endpoint}/")
          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = true
          http.open_timeout = timeout
          http.read_timeout = timeout

          req = Net::HTTP::Post.new(uri.path.presence || "/")
          req["Content-Type"] = "application/x-www-form-urlencoded"
          req["Accept"] = "application/json"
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

        # RFC3986 百分号编码（阿里云要求）
        def pct(value)
          CGI
            .escape(value.to_s)
            .gsub("+", "%20")
            .gsub("*", "%2A")
            .gsub("%7E", "~")
        end
      end
    end
  end
end

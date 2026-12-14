# frozen_string_literal: true

# 签名实现的格式与结构校验
#
# 说明：签名值的正确性最终必须用真实凭据联调验证；
# 这里固化的是"结构不变量"，防止重构时破坏协议格式。
RSpec.describe "Captcha Guard signatures" do
  describe DiscourseCaptchaGuard::Signatures::TencentTc3 do
    it "生成符合 TC3 规范的 Authorization 头" do
      captured = nil

      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      response = instance_double(Net::HTTPResponse, code: "200", body: '{"Response":{}}')
      allow(http).to receive(:request) do |req|
        captured = req
        response
      end

      described_class.call(
        action: "DescribeCaptchaResult",
        secret_id: "AKIDtest",
        secret_key: "secret",
        payload: { "CaptchaAppId" => 1 },
      )

      auth = captured["Authorization"]
      expect(auth).to match(%r{\ATC3-HMAC-SHA256 Credential=AKIDtest/\d{4}-\d{2}-\d{2}/captcha/tc3_request})
      expect(auth).to include("SignedHeaders=content-type;host")
      expect(auth).to match(/Signature=[0-9a-f]{64}\z/)
      expect(captured["X-TC-Action"]).to eq("DescribeCaptchaResult")
      expect(captured["X-TC-Version"]).to eq("2019-07-22")
    end
  end

  describe DiscourseCaptchaGuard::Signatures::AliyunRpc do
    it "请求体包含规范参数与 Signature，且对特殊字符正确编码" do
      captured = nil

      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:new).and_return(http)
      allow(http).to receive(:use_ssl=)
      allow(http).to receive(:open_timeout=)
      allow(http).to receive(:read_timeout=)

      response = instance_double(Net::HTTPResponse, code: "200", body: '{"Code":"Success"}')
      allow(http).to receive(:request) do |req|
        captured = req
        response
      end

      described_class.call(
        endpoint: "captcha.cn-shanghai.aliyuncs.com",
        action: "VerifyIntelligentCaptcha",
        version: "2023-03-05",
        region: "cn-shanghai",
        access_key_id: "testid",
        access_key_secret: "testsecret",
        params: { "SceneId" => "6ae6d5yk", "CaptchaVerifyParam" => '{"a":"b c"}' },
      )

      body = captured.body
      expect(body).to include("Action=VerifyIntelligentCaptcha")
      expect(body).to include("SignatureVersion=1.0")
      expect(body).to include("SignatureMethod=HMAC-SHA1")
      expect(body).to match(/Signature=[A-Za-z0-9%]+/)
      # 空格必须编码为 %20（RFC3986），不能是 +
      expect(body).to include("%20")
      expect(body).not_to include("+")
    end
  end
end

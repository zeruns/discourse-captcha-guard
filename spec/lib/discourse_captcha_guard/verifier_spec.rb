# frozen_string_literal: true

# 统一校验入口的容灾策略
RSpec.describe DiscourseCaptchaGuard::Verifier do
  let(:provider) { DiscourseCaptchaGuard::Providers::Arithmetic.new }

  before do
    SiteSetting.captcha_guard_fail_open = true
  end

  def stub_result(status)
    allow_any_instance_of(DiscourseCaptchaGuard::Providers::Arithmetic).to receive(
      :verify,
    ).and_return(DiscourseCaptchaGuard::Providers::Result.new(status: status))
  end

  describe "三分法收敛" do
    it "success → 放行" do
      stub_result(:success)
      expect(described_class.decision("t", scene: "post")).to eq(:ok)
    end

    it "failed（厂商明确拒绝）→ 拦截" do
      stub_result(:failed)
      expect(described_class.decision("t", scene: "post")).to eq(:blocked)
    end

    it "transient + fail_open=true → 放行" do
      SiteSetting.captcha_guard_fail_open = true
      stub_result(:transient)
      expect(described_class.decision("t", scene: "post")).to eq(:ok)
    end

    it "transient + fail_open=false → 拦截" do
      SiteSetting.captcha_guard_fail_open = false
      stub_result(:transient)
      expect(described_class.decision("t", scene: "post")).to eq(:blocked)
    end
  end

  describe "未配置密钥" do
    it "腾讯云未配 SecretId 时 configured? 为 false" do
      SiteSetting.captcha_guard_tencent_captcha_app_id = "123"
      SiteSetting.captcha_guard_tencent_app_secret_key = "abc"
      SiteSetting.captcha_guard_tencent_secret_id = ""
      SiteSetting.captcha_guard_tencent_secret_key = ""

      expect(DiscourseCaptchaGuard::Providers::Tencent.new.configured?).to be false
    end

    it "阿里云缺少 AccessKeyId 时 configured? 为 false" do
      SiteSetting.captcha_guard_aliyun_prefix = "5ygog0"
      SiteSetting.captcha_guard_aliyun_scene_id = "6ae6d5yk"
      SiteSetting.captcha_guard_aliyun_access_key_id = ""
      SiteSetting.captcha_guard_aliyun_access_key_secret = "secret"

      expect(DiscourseCaptchaGuard::Providers::Aliyun.new.configured?).to be false
    end

    it "Turnstile 缺少密钥时 configured? 为 false" do
      SiteSetting.captcha_guard_turnstile_site_key = ""
      SiteSetting.captcha_guard_turnstile_secret_key = ""

      expect(DiscourseCaptchaGuard::Providers::Turnstile.new.configured?).to be false
    end

    it "算式验证码无需外部配置" do
      expect(DiscourseCaptchaGuard::Providers::Arithmetic.new.configured?).to be true
    end
  end

  describe ".client_config" do
    it "不包含任何密钥字段" do
      SiteSetting.captcha_guard_aliyun_access_key_secret = "SUPER_SECRET_VALUE"
      SiteSetting.captcha_guard_provider = "aliyun"

      json = described_class.client_config.to_json

      expect(json).not_to include("SUPER_SECRET_VALUE")
    end
  end
end

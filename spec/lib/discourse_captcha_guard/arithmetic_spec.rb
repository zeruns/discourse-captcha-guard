# frozen_string_literal: true

# 算式验证码：出题 / 校验 / 防重放 / 过期
RSpec.describe DiscourseCaptchaGuard::Providers::Arithmetic do
  subject(:provider) { described_class.new }

  before do
    SiteSetting.captcha_guard_arithmetic_max = 20
    SiteSetting.captcha_guard_arithmetic_allow_multiply = false
  end

  def stored_answer(id)
    raw = Discourse.redis.get("captcha_guard:arith:#{id}")
    raw && JSON.parse(raw)["answer"]
  end

  def solve(id)
    digest = stored_answer(id)
    (-500..500).each { |n| return n if Digest::SHA256.hexdigest(n.to_s) == digest }
    nil
  end

  describe "#generate" do
    it "返回 id 与 data URI 形式的 SVG" do
      data = provider.generate(ip: "127.0.0.1")

      expect(data[:id]).to be_present
      expect(data[:data_uri]).to start_with("data:image/svg+xml;base64,")
    end

    it "答案只以 SHA256 摘要存储" do
      data = provider.generate(ip: "127.0.0.1")
      expect(stored_answer(data[:id]).length).to eq(64)
    end

    it "生成的算式结果非负" do
      20.times do
        data = provider.generate(ip: "127.0.0.1")
        expect(solve(data[:id])).to be >= 0
      end
    end
  end

  describe "#check_answer" do
    it "错误答案被拒绝" do
      data = provider.generate(ip: "127.0.0.1")
      result = provider.check_answer(id: data[:id], answer: "99999", ip: "127.0.0.1")

      expect(result[:ok]).to be false
      expect(result[:reason]).to eq(:wrong)
    end

    it "连续输错 3 次后题目作废" do
      data = provider.generate(ip: "127.0.0.1")
      3.times { provider.check_answer(id: data[:id], answer: "99999", ip: "127.0.0.1") }

      expect(stored_answer(data[:id])).to be_nil
    end

    it "正确答案返回一次性 proof token" do
      data = provider.generate(ip: "127.0.0.1")
      result = provider.check_answer(id: data[:id], answer: solve(data[:id]).to_s, ip: "127.0.0.1")

      expect(result[:ok]).to be true
      expect(result[:token]).to start_with("arith.")
    end

    it "过期或未知的题目返回 :expired" do
      result = provider.check_answer(id: "nonexistent", answer: "1", ip: "127.0.0.1")
      expect(result[:reason]).to eq(:expired)
    end
  end

  describe "#verify" do
    it "proof token 校验成功后不可重放" do
      data = provider.generate(ip: "127.0.0.1")
      token = provider.check_answer(id: data[:id], answer: solve(data[:id]).to_s, ip: "127.0.0.1")[:token]

      expect(provider.verify(token).status).to eq(:success)
      expect(provider.verify(token).status).to eq(:failed)
    end

    it "伪造 token 被拒绝" do
      expect(provider.verify("arith.fake").status).to eq(:failed)
      expect(provider.verify(nil).status).to eq(:failed)
      expect(provider.verify("random").status).to eq(:failed)
    end
  end
end

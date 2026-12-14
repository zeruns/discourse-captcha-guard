# frozen_string_literal: true

# 邮箱验证码流程（注册真正的入口）的拦截验证
#
# 站点若开启 enable_local_logins_via_email，注册走的是
# POST /session/login-code → 发邮件 → 校验码 → 建号，
# 不经过 UsersController#create。因此必须在此处拦截，
# 否则注册完全不受验证码保护（也会被当作邮件轰炸放大器）。
RSpec.describe "captcha guard login code", type: :request do
  before do
    SiteSetting.captcha_guard_enabled = true
    SiteSetting.captcha_guard_provider = "arithmetic"
    SiteSetting.captcha_guard_on_signup = true
    SiteSetting.captcha_guard_yield_to_official = false
    SiteSetting.captcha_guard_fail_open = true
    SiteSetting.captcha_guard_pass_ttl_minutes = 30
  end

  def solve_token
    provider = DiscourseCaptchaGuard::Providers::Arithmetic.new
    data = provider.generate(ip: "127.0.0.1")
    digest = JSON.parse(Discourse.redis.get("captcha_guard:arith:#{data[:id]}"))["answer"]
    answer = (-500..500).find { |n| Digest::SHA256.hexdigest(n.to_s) == digest }
    provider.check_answer(id: data[:id], answer: answer.to_s, ip: "127.0.0.1")[:token]
  end

  def request_code(email:, signup: true)
    post "/session/login-code.json", params: { email: email, signup: signup }
  end

  it "未完成验证时不发送验证码邮件，并返回 captcha_required" do
    expect { request_code(email: "newbie@example.com") }.not_to change {
      ActionMailer::Base.deliveries.size
    }

    body = JSON.parse(response.body)
    expect(body["captcha_required"]).to be true
    expect(body["error"]).to be_present
  end

  it "完成验证且暂存 token 后，正常进入发码流程" do
    token = solve_token
    post "/captcha-guard/stage.json", params: { scene: "signup", token: token }
    expect(response.status).to eq(200)

    request_code(email: "newbie2@example.com")
    body = JSON.parse(response.body)
    expect(body["captcha_required"]).to be_nil
  end

  it "同一邮箱在通行证有效期内重发验证码无需再次验证" do
    token = solve_token
    post "/captcha-guard/stage.json", params: { scene: "signup", token: token }
    request_code(email: "repeat@example.com")

    # 第二次（模拟"重新发送"）不带 token
    request_code(email: "repeat@example.com")
    body = JSON.parse(response.body)
    expect(body["captcha_required"]).to be_nil
  end

  it "邀请流程不验证（invite_key 由核心自行校验）" do
    post "/session/login-code.json", params: { email: "invited@example.com", signup: true, invite_key: "abc" }
    # 邀请无效会由核心返回错误，但不应是验证码错误
    expect(JSON.parse(response.body)["captcha_required"]).to be_nil
  end
end

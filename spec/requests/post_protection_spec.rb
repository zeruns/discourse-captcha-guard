# frozen_string_literal: true

# 发帖拦截的集成验证：确认控制器扩展与参数白名单真正生效
RSpec.describe "captcha guard post protection", type: :request do
  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[0]) }
  fab!(:category) { Fabricate(:category) }
  fab!(:topic) { Fabricate(:topic, category: category) }
  fab!(:first_post) { Fabricate(:post, topic: topic) }

  before do
    SiteSetting.captcha_guard_enabled = true
    SiteSetting.captcha_guard_provider = "arithmetic"
    SiteSetting.captcha_guard_trust_level_exempt = 0
    SiteSetting.captcha_guard_on_first_post = true
    SiteSetting.captcha_guard_on_every_post = false
    SiteSetting.captcha_guard_pass_ttl_minutes = 0
    SiteSetting.captcha_guard_fail_open = true
    DiscourseCaptchaGuard::Current&.reset if defined?(DiscourseCaptchaGuard::Current)
  end

  def create_post(token: nil)
    params = { raw: "This is a captcha guard test reply.", topic_id: topic.id }
    params[:captcha_guard_token] = token if token
    post "/posts.json", params: params
  end

  it "缺少 token 的首次发帖被拒（403），且不落库" do
    sign_in(user)
    before_count = topic.posts.count

    create_post

    expect(response.status).to eq(403)
    expect(topic.posts.count).to eq(before_count)
  end

  it "伪造 token 被拒" do
    sign_in(user)
    create_post(token: "arith.deadbeef")
    expect(response.status).to eq(403)
  end

  it "合法 proof token 可以正常发帖" do
    provider = DiscourseCaptchaGuard::Providers::Arithmetic.new
    data = provider.generate(ip: "127.0.0.1")

    # 反推答案
    digest = JSON.parse(Discourse.redis.get("captcha_guard:arith:#{data[:id]}"))["answer"]
    answer = (-500..500).find { |n| Digest::SHA256.hexdigest(n.to_s) == digest }
    token = provider.check_answer(id: data[:id], answer: answer.to_s, ip: "127.0.0.1")[:token]

    sign_in(user)
    create_post(token: token)

    expect(response.status).to eq(200)
    expect(topic.posts.count).to be > 0
  end

  it "staff 豁免，不需要 token" do
    sign_in(Fabricate(:admin))
    create_post
    expect(response.status).to eq(200)
    expect(JSON.parse(response.body)["errors"]).to be_blank
  end

  it "非首次发帖且未开启每次都验证时，不需要 token" do
    user.user_stat.update_columns(post_count: 5)
    sign_in(user)
    create_post
    expect(response.status).to eq(200)
  end

  it "插件关闭时不拦截" do
    SiteSetting.captcha_guard_enabled = false
    sign_in(user)
    create_post
    expect(response.status).to eq(200)
  end
end

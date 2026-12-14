# frozen_string_literal: true

# 场景需求与豁免判定
RSpec.describe DiscourseCaptchaGuard::Requirement do
  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[0]) }
  fab!(:tl4_user) { Fabricate(:user, trust_level: TrustLevel[4]) }
  fab!(:admin) { Fabricate(:admin) }

  before do
    SiteSetting.captcha_guard_enabled = true
    SiteSetting.captcha_guard_trust_level_exempt = 2
    SiteSetting.captcha_guard_pass_ttl_minutes = 30
    SiteSetting.captcha_guard_on_first_post = true
    SiteSetting.captcha_guard_on_every_post = false
    SiteSetting.captcha_guard_login_mode = "after_failures"
    SiteSetting.captcha_guard_login_fail_threshold = 3
    SiteSetting.captcha_guard_yield_to_official = false
  end

  describe "总开关" do
    it "关闭时所有场景都不需要验证" do
      SiteSetting.captcha_guard_enabled = false

      expect(described_class.needed_for_signup?).to be false
      expect(described_class.needed_for_login?("anyone")).to be false
      expect(described_class.needed_for_post?(user)).to be false
    end
  end

  describe "豁免规则" do
    it "staff 豁免" do
      expect(described_class.exempt?(admin)).to be true
    end

    it "信任等级达标豁免" do
      expect(described_class.exempt?(tl4_user)).to be true
    end

    it "低信任等级不豁免" do
      expect(described_class.exempt?(user)).to be false
    end

    it "信任等级豁免设为 0 时按等级不豁免" do
      SiteSetting.captcha_guard_trust_level_exempt = 0
      expect(described_class.exempt?(tl4_user)).to be false
    end

    it "指定群组成员豁免" do
      group = Fabricate(:group, name: "captcha_exempt")
      group.add(user)
      SiteSetting.captcha_guard_exempt_groups = "captcha_exempt"

      expect(described_class.exempt?(user)).to be true
    end
  end

  describe "登录策略" do
    it "after_failures：未达阈值不验证" do
      expect(described_class.needed_for_login?(user.username)).to be false
    end

    it "after_failures：达到阈值后要求验证" do
      3.times { DiscourseCaptchaGuard::TokenStore.bump_login_failure(user.username) }
      expect(described_class.needed_for_login?(user.username)).to be true
    end

    it "always：始终要求验证" do
      SiteSetting.captcha_guard_login_mode = "always"
      expect(described_class.needed_for_login?("anyone")).to be true
    end

    it "never：从不验证" do
      SiteSetting.captcha_guard_login_mode = "never"
      5.times { DiscourseCaptchaGuard::TokenStore.bump_login_failure(user.username) }
      expect(described_class.needed_for_login?(user.username)).to be false
    end
  end

  describe "发帖策略" do
    it "首次发帖需要验证" do
      expect(described_class.needed_for_post?(user)).to be true
    end

    it "非首次且未开启每次都验证时不需要" do
      user.user_stat.update_columns(post_count: 5)
      expect(described_class.needed_for_post?(user.reload)).to be false
    end

    it "开启每次都验证时需要" do
      user.user_stat.update_columns(post_count: 5)
      SiteSetting.captcha_guard_on_every_post = true
      expect(described_class.needed_for_post?(user.reload)).to be true
    end

    it "短期通行证有效期内不再验证" do
      user.user_stat.update_columns(post_count: 5)
      SiteSetting.captcha_guard_on_every_post = true
      DiscourseCaptchaGuard::TokenStore.pass!(user.id, "post", 30)

      expect(described_class.needed_for_post?(user.reload)).to be false
    end

    it "私信在未开启时跳过" do
      user.user_stat.update_columns(post_count: 5)
      SiteSetting.captcha_guard_on_every_post = true

      expect(
        described_class.needed_for_post?(user.reload, archetype: Archetype.private_message),
      ).to be false
    end
  end

  describe "与官方插件互斥" do
    it "官方 discourse-captcha 启用时注册/登录让位" do
      SiteSetting.captcha_guard_yield_to_official = true
      SiteSetting.discourse_captcha_enabled = true
      SiteSetting.discourse_captcha_provider = "hcaptcha"

      expect(described_class.needed_for_signup?).to be false
      expect(described_class.needed_for_login?("any")).to be false
    ensure
      SiteSetting.discourse_captcha_enabled = false
    end
  end
end

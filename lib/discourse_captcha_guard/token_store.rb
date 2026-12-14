# frozen_string_literal: true

# 验证码相关状态的 Redis 存储
#
# 【安全设计】
#   1. 算式答案只存 SHA256 摘要，不存明文；
#   2. 挑战与通行证都是"一次性"（GETDEL 原子消费），防重放；
#   3. 所有键都带 TTL，不产生垃圾数据；
#   4. 厂商 token 额外记 used 标记，防止同一 token 被并发复用。
module ::DiscourseCaptchaGuard
  module TokenStore
    PREFIX = "captcha_guard"
    ARITHMETIC_TTL = 120      # 算式挑战有效期 2 分钟
    PROOF_TTL = 300           # 算式答对后的通行证有效期 5 分钟
    USED_TTL = 300            # 厂商 token 防重放窗口（与厂商 TTL 对齐）
    LOGIN_FAIL_TTL = 3600     # 登录失败计数窗口 1 小时

    class << self
      def redis
        Discourse.redis
      end

      # ---------- 算式挑战 ----------
      def create_challenge(id:, answer:, ip:)
        key = arith_key(id)
        redis.setex(
          key,
          ARITHMETIC_TTL,
          { "answer" => digest(answer), "ip" => ip.to_s, "tries" => 0 }.to_json,
        )
      end

      # 读取并递增尝试次数（不消费，允许少量输错）
      def fetch_challenge(id)
        raw = redis.get(arith_key(id))
        return nil if raw.blank?
        JSON.parse(raw)
      rescue JSON::ParserError
        nil
      end

      def record_try(id)
        data = fetch_challenge(id)
        return unless data
        data["tries"] = data["tries"].to_i + 1
        # 错误次数达到上限即销毁，强制换题
        if data["tries"] >= 3
          redis.del(arith_key(id))
        else
          redis.setex(arith_key(id), ARITHMETIC_TTL, data.to_json)
        end
      end

      def consume_challenge(id)
        getdel(arith_key(id))
      end

      # ---------- 算式答对后的通行证 ----------
      def store_proof(token:, scene:, ip:)
        redis.setex(
          proof_key(token),
          PROOF_TTL,
          { "scene" => scene.to_s, "ip" => ip.to_s }.to_json,
        )
      end

      def consume_proof(token)
        raw = getdel(proof_key(token))
        return nil if raw.blank?
        JSON.parse(raw)
      rescue JSON::ParserError
        nil
      end

      # ---------- 厂商 token 防重放 ----------
      # 返回 true 表示首次见到（可用），false 表示已被使用过
      def claim_token(token)
        key = used_key(token)
        # SET NX EX 原子占位
        redis.set(key, "1", nx: true, ex: USED_TTL) ? true : false
      end

      # ---------- 短期免验证通行 ----------
      def pass!(user_id, scene, ttl_minutes)
        minutes = ttl_minutes.to_i
        return if minutes <= 0 || user_id.blank?
        redis.setex(pass_key(user_id, scene), minutes * 60, "1")
      end

      def passed?(user_id, scene)
        return false if user_id.blank?
        redis.get(pass_key(user_id, scene)).present?
      end

      # ---------- 邮箱验证码流程通行证 ----------
      # 按邮箱哈希存储，使"重新发送验证码"能复用已通过的验证，
      # 避免用户每次重发都要重新做验证码
      def pass_login_code!(email, ttl_minutes)
        return if email.blank? || ttl_minutes.to_i <= 0
        redis.setex(login_code_key(email), ttl_minutes.to_i * 60, "1")
      end

      def login_code_passed?(email)
        return false if email.blank?
        redis.get(login_code_key(email)).present?
      end

      # ---------- 登录失败计数 ----------
      def bump_login_failure(login)
        return if login.blank?
        key = login_fail_key(login)
        count = redis.incr(key)
        redis.expire(key, LOGIN_FAIL_TTL) if count == 1
        count
      end

      def login_failures(login)
        return 0 if login.blank?
        redis.get(login_fail_key(login)).to_i
      end

      def clear_login_failures(login)
        return if login.blank?
        redis.del(login_fail_key(login))
      end

      private

      def getdel(key)
        if redis.respond_to?(:getdel)
          redis.getdel(key)
        else
          value = redis.get(key)
          redis.del(key) if value
          value
        end
      end

      def digest(value)
        Digest::SHA256.hexdigest(value.to_s.strip.downcase)
      end

      # 所有键都做摘要，避免把用户输入（登录名、token）明文写进 Redis
      def safe(str)
        Digest::SHA256.hexdigest(str.to_s)[0, 32]
      end

      def arith_key(id)
        "#{PREFIX}:arith:#{id}"
      end

      def proof_key(token)
        "#{PREFIX}:proof:#{safe(token)}"
      end

      def used_key(token)
        "#{PREFIX}:used:#{safe(token)}"
      end

      def pass_key(user_id, scene)
        "#{PREFIX}:pass:#{user_id}:#{scene}"
      end

      def login_code_key(email)
        "#{PREFIX}:login_code:#{safe(email.to_s.strip.downcase)}"
      end

      def login_fail_key(login)
        "#{PREFIX}:loginfail:#{safe(login.to_s.strip.downcase)}"
      end
    end
  end
end

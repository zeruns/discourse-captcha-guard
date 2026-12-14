# frozen_string_literal: true

# 自研算式图片验证码
#
# 流程：出题（/captcha-guard/challenge）→ 用户填答案 → /captcha-guard/arithmetic/verify
#       → 答对返回一次性 proof token → 提交表单时携带该 token
#
# 强度说明：定位为"防初级脚本"，不能替代行为验证码（可被 OCR/打码平台破解）。
# 安全边界靠：一次性消费 + 短 TTL + 错误次数上限 + IP 限流。
module ::DiscourseCaptchaGuard
  module Providers
    class Arithmetic < Base
      PROOF_TOKEN_PREFIX = "arith"

      def name
        "arithmetic"
      end

      def configured?
        true
      end

      # 生成题目与 SVG
      # @return [Hash] { id:, svg: }
      def generate(ip: nil)
        a, b, operator = build_expression
        answer = evaluate(a, b, operator)
        id = SecureRandom.hex(16)

        TokenStore.create_challenge(id: id, answer: answer, ip: ip)

        svg = SvgRenderer.render("#{a} #{operator} #{b} = ?")
        # 以 data URI 返回，前端用 <img> 渲染：
        # 避免 htmlSafe 注入面，同时不受 CSP inline-script 限制
        data_uri = "data:image/svg+xml;base64,#{Base64.strict_encode64(svg)}"

        { id: id, svg: svg, data_uri: data_uri }
      end

      # 校验用户答案，成功则发放 proof token
      # @return [Hash] { ok:, token: }
      def check_answer(id:, answer:, ip: nil)
        data = TokenStore.fetch_challenge(id)
        return { ok: false, reason: :expired } if data.nil?

        expected = data["answer"].to_s
        given = Digest::SHA256.hexdigest(answer.to_s.strip.downcase)

        if expected == given
          TokenStore.consume_challenge(id)
          token = "#{PROOF_TOKEN_PREFIX}.#{SecureRandom.hex(24)}"
          TokenStore.store_proof(token: token, scene: SCENE_POST, ip: ip)
          { ok: true, token: token }
        else
          TokenStore.record_try(id)
          { ok: false, reason: :wrong }
        end
      end

      def verify(token, scene: nil, ip: nil)
        return Result.failed(code: "missing_token") if token.blank?
        return Result.failed(code: "bad_token") unless token.to_s.start_with?("#{PROOF_TOKEN_PREFIX}.")

        proof = TokenStore.consume_proof(token)
        return Result.failed(code: "proof_expired") if proof.nil?

        Result.success
      end

      def client_config
        { "max" => SiteSetting.captcha_guard_arithmetic_max.to_i }
      end

      private

      def build_expression
        max = SiteSetting.captcha_guard_arithmetic_max.to_i.clamp(5, 99)
        allow_mul = SiteSetting.captcha_guard_arithmetic_allow_multiply

        if allow_mul && rand < 0.25
          # 乘法：限制因数，避免答案过大
          a = rand(2..9)
          b = rand(2..9)
          [a, b, "×"]
        else
          op = rand < 0.5 ? "+" : "-"
          if op == "+"
            a = rand(1..max)
            b = rand(1..max)
            [a, b, "+"]
          else
            # 保证结果非负：先取大数
            a = rand(2..max)
            b = rand(1..(a - 1))
            [a, b, "-"]
          end
        end
      end

      def evaluate(a, b, operator)
        case operator
        when "+" then a + b
        when "-" then a - b
        when "×" then a * b
        end
      end
    end

    # 极简 SVG 渲染：零外部依赖（不依赖 ImageMagick / 字体文件），
    # 通过随机旋转、位移、干扰线、噪点提高 OCR 成本。
    module SvgRenderer
      WIDTH = 160
      HEIGHT = 56

      class << self
        def render(text)
          chars = text.chars
          parts = []

          # 背景
          parts << %(<rect width="#{WIDTH}" height="#{HEIGHT}" fill="##{rand(0xf0..0xff).to_s(16)}#{rand(0xf0..0xff).to_s(16)}#{rand(0xf0..0xff).to_s(16)}" rx="4"/>)

          # 干扰线
          3.times do
            x1 = rand(0..WIDTH); y1 = rand(0..HEIGHT)
            x2 = rand(0..WIDTH); y2 = rand(0..HEIGHT)
            color = random_dark_color
            parts << %(<line x1="#{x1}" y1="#{y1}" x2="#{x2}" y2="#{y2}" stroke="#{color}" stroke-width="1" opacity="0.35"/>)
          end

          # 噪点
          28.times do
            parts << %(<circle cx="#{rand(0..WIDTH)}" cy="#{rand(0..HEIGHT)}" r="#{rand(1..2)}" fill="#{random_dark_color}" opacity="0.28"/>)
          end

          # 文字：逐字随机旋转与纵向偏移
          base_x = 12
          step = ((WIDTH - 24).to_f / chars.length).round(2)
          chars.each_with_index do |ch, i|
            next if ch == " "
            x = (base_x + i * step + rand(-2..2)).round(2)
            y = (HEIGHT / 2 + 8 + rand(-5..5)).round(2)
            rotate = rand(-18..18)
            size = rand(20..26)
            parts << %(<text x="#{x}" y="#{y}" font-family="'DejaVu Sans',Verdana,Arial,sans-serif" font-size="#{size}" font-weight="bold" fill="#{random_dark_color}" transform="rotate(#{rotate} #{x} #{y})">#{escape(ch)}</text>)
          end

          %(<svg xmlns="http://www.w3.org/2000/svg" width="#{WIDTH}" height="#{HEIGHT}" viewBox="0 0 #{WIDTH} #{HEIGHT}">#{parts.join}</svg>)
        end

        private

        def random_dark_color
          format("#%02x%02x%02x", rand(20..90), rand(20..90), rand(20..90))
        end

        def escape(char)
          case char
          when "&" then "&amp;"
          when "<" then "&lt;"
          when ">" then "&gt;"
          when '"' then "&quot;"
          when "'" then "&apos;"
          else char
          end
        end
      end
    end
  end
end

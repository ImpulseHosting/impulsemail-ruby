# frozen_string_literal: true

require "openssl"

module ImpulseMail
  module WebhooksHelper
    module_function

    def sign(raw_body, timestamp, secret)
      payload = "#{timestamp}.#{raw_body}"
      "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', secret.to_s, payload)}"
    end

    def verify(raw_body, timestamp, signature, secret, tolerance: 300, now: Time.now.to_i)
      return false if secret.nil? || secret.to_s.empty?
      return false unless tolerance.is_a?(Numeric) && tolerance.finite? && tolerance > 0

      ts_str = timestamp.to_s.strip
      return false unless ts_str.match?(/\A\d+\z/)

      ts = ts_str.to_i
      return false if (now.to_i - ts).abs > tolerance

      sig = signature.to_s.strip
      return false unless sig.start_with?("sha256=") && sig.bytesize == 71

      expected = sign(raw_body, ts, secret)
      secure_compare(expected, sig)
    end

    def verify_headers(raw_body, headers, secret, tolerance: 300, now: Time.now.to_i)
      norm = {}
      (headers || {}).each { |k, v| norm[k.to_s.downcase] = v }
      verify(
        raw_body,
        norm["x-impulse-timestamp"],
        norm["x-impulse-signature"],
        secret,
        tolerance: tolerance,
        now: now
      )
    end

    def secure_compare(a, b)
      return false unless a.bytesize == b.bytesize

      l = a.unpack("C*")
      r = b.unpack("C*")
      res = 0
      l.zip(r) { |x, y| res |= x ^ y }
      res == 0
    end
  end
end

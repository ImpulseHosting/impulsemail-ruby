# frozen_string_literal: true

require "minitest/autorun"
require "socket"
require "json"
require "base64"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "impulsemail"

class ImpulseMailTest < Minitest::Test
  def setup
    @captured = []
    @server = TCPServer.new("127.0.0.1", 0)
    @port = @server.addr[1]
    @running = true
    @thread = Thread.new do
      while @running
        begin
          sock = @server.accept
        rescue IOError, Errno::EBADF
          break
        end
        req_line = sock.gets
        next unless req_line

        method, path, = req_line.split(" ")
        headers = {}
        while (line = sock.gets) && line != "\r\n"
          k, v = line.split(":", 2)
          headers[k.downcase.strip] = v.strip if k && v
        end
        len = headers["content-length"].to_i
        body_raw = len > 0 ? sock.read(len) : ""
        parsed = body_raw.empty? ? nil : JSON.parse(body_raw)
        @captured << { method: method, path: path, headers: headers, body: parsed }

        status, resp_body =
          case [method, path]
          when ["POST", "/v1/send"]
            [202, { message_uid: "m_rb_01", accepted: 1, suppressed: [] }]
          when ["GET", "/v1/domains"]
            [200, { domains: [{ domain: "example.com", verified: true }], total: 1 }]
          when ["GET", "/v1/shield/summary?domain=example.com"]
            [200, { domain: "example.com", posture: "enforced" }]
          when ["GET", "/healthz"]
            [200, { ok: true }]
          else
            [404, { error: "not_found", detail: "unknown route" }]
          end

        json = JSON.generate(resp_body)
        sock.write("HTTP/1.1 #{status} OK\r\nContent-Type: application/json\r\nContent-Length: #{json.bytesize}\r\nConnection: close\r\n\r\n#{json}")
        sock.close
      end
    end
  end

  def teardown
    @running = false
    @server.close rescue nil
    @thread.kill rescue nil
  end

  def test_send_domains_shield_and_health
    client = ImpulseMail::Client.new(api_key: "imk_rb", base_url: "http://127.0.0.1:#{@port}")
    res = client.emails.send(
      {
        from: "Acme <hello@example.com>",
        to: "ada@example.org",
        subject: "Hello Ruby",
        html: "<p>Hi</p>",
        text: "Hi",
        tags: { flow: "auth" }
      },
      idempotency_key: "rb-1"
    )
    assert_equal "m_rb_01", res["message_uid"]
    req = @captured.last
    assert_equal "Bearer imk_rb", req[:headers]["authorization"]
    assert_equal "impulsemail-ruby/0.3.0", req[:headers]["user-agent"]
    assert_equal "rb-1", req[:headers]["idempotency-key"]
    assert_equal [{ "name" => "flow", "value" => "auth" }], req[:body]["tags"]

    assert_equal "example.com", client.domains.list["domains"][0]["domain"]
    assert_equal "enforced", client.shield.summary(domain: "example.com")["posture"]
    assert_equal true, client.health["ok"]
  end

  def test_action_mailer_delivery_method
    dm = ImpulseMail::ActionMailer::DeliveryMethod.new(
      api_key: "imk_rails",
      base_url: "http://127.0.0.1:#{@port}",
      stream: "transactional",
      list_unsubscribe: false
    )

    body_stub = Struct.new(:decoded)
    part_stub = Struct.new(:body)
    att_stub = Struct.new(:filename, :body, :mime_type)
    mail_class = Struct.new(:from, :to, :cc, :bcc, :reply_to, :subject, :html_part, :text_part, :attachments, :header, :message_id)
    mail = mail_class.new(
      ["hello@example.com"],
      ["ada@example.org"],
      [],
      [],
      ["support@example.com"],
      "Rails Reset",
      part_stub.new(body_stub.new("<p>Reset</p>")),
      part_stub.new(body_stub.new("Reset")),
      [att_stub.new("doc.txt", body_stub.new("hello"), "text/plain")],
      { "X-ImpulseMail-Idempotency-Key" => "rails-idem-7" },
      nil
    )

    res = dm.deliver!(mail)
    assert_equal "m_rb_01", res["message_uid"]
    assert_equal "m_rb_01", mail.message_id
    req = @captured.last
    assert_equal "rails-idem-7", req[:headers]["idempotency-key"]
    assert_equal "transactional", req[:body]["stream"]
    assert_equal false, req[:body]["list_unsubscribe"]
    assert_equal Base64.strict_encode64("hello"), req[:body]["attachments"][0]["content"]
  end

  def test_webhook_hmac_and_path_traversal_guard
    secret = "whsec_rb"
    body = '{"event_uid":"ev_1"}'
    now = 1_765_000_000
    sig = ImpulseMail::WebhooksHelper.sign(body, now, secret)

    assert ImpulseMail::WebhooksHelper.verify(body, now, sig, secret, tolerance: 300, now: now + 5)
    refute ImpulseMail::WebhooksHelper.verify(body, now, sig, secret, tolerance: 300, now: now + 301)
    refute ImpulseMail::WebhooksHelper.verify(body + "x", now, sig, secret, tolerance: 300, now: now)

    client = ImpulseMail::Client.new(api_key: "imk_rb", base_url: "http://127.0.0.1:#{@port}")
    assert_raises(ArgumentError) { client.domains.get("../etc/passwd") }
    assert_raises(ArgumentError) { client.webhooks.get(0) }
  end
end

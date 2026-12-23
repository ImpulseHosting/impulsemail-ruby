# frozen_string_literal: true

require "json"
require "net/http"
require "uri"
require "cgi"
require_relative "version"
require_relative "error"
require_relative "webhooks"

module ImpulseMail
  module Validation
    CONTROL_RE = /[\x00-\x1f\x7f]/
    DOMAIN_RE  = /\A(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+(?:[a-z]{2,63}|xn--[a-z0-9-]{2,59})\z/
    POS_INT_RE = /\A[1-9]\d*\z/

    module_function

    def safe_segment(value, label = "id")
      s = value.to_s.strip
      if s.empty? || s.length > 254 || s.include?("..") || s.include?("/") || s.include?("\\") || CONTROL_RE.match?(s)
        raise ArgumentError, "Invalid #{label}"
      end

      CGI.escape(s)
    end

    def safe_domain(domain)
      d = domain.to_s.strip.downcase.sub(/\.\z/, "")
      raise ArgumentError, "Invalid domain" unless DOMAIN_RE.match?(d)

      d
    end

    def safe_int_id(id, label = "id")
      s = id.to_s.strip
      raise ArgumentError, "Invalid #{label}" unless POS_INT_RE.match?(s)

      s
    end

    def query_string(params)
      pairs = []
      (params || {}).each do |k, v|
        next if v.nil? || (v.is_a?(String) && v.empty?)

        pairs << "#{CGI.escape(k.to_s)}=#{CGI.escape(v.to_s)}"
      end
      pairs.empty? ? "" : "?#{pairs.join('&')}"
    end

    def normalize_tags(tags)
      return nil if tags.nil?
      return tags.map { |k, v| { "name" => k.to_s, "value" => v.to_s } } if tags.is_a?(Hash)

      tags
    end
  end

  class Resource
    def initialize(client)
      @client = client
    end
  end

  class EmailsResource < Resource
    def send(params = {}, idempotency_key: nil)
      body = {}
      params.each { |k, v| body[k.to_s] = v unless v.nil? }
      idem = idempotency_key || body.delete("idempotency_key")
      body["to"] = [body["to"]] if body["to"].is_a?(String)
      body["cc"] = [body["cc"]] if body["cc"].is_a?(String)
      body["bcc"] = [body["bcc"]] if body["bcc"].is_a?(String)
      body["tags"] = Validation.normalize_tags(body["tags"]) if body.key?("tags")
      headers = idem ? { "Idempotency-Key" => idem.to_s } : {}
      @client.request("POST", "/v1/send", body: body, headers: headers)
    end

    def batch(messages, idempotency_key: nil)
      encoded = messages.map do |m|
        h = {}
        m.each { |k, v| h[k.to_s] = v unless v.nil? }
        h["to"] = [h["to"]] if h["to"].is_a?(String)
        h["tags"] = Validation.normalize_tags(h["tags"]) if h.key?("tags")
        h
      end
      headers = idempotency_key ? { "Idempotency-Key" => idempotency_key.to_s } : {}
      @client.request("POST", "/v1/send/batch", body: { "messages" => encoded }, headers: headers)
    end

    def get(message_uid)
      @client.request("GET", "/v1/messages/#{Validation.safe_segment(message_uid, 'message_uid')}")
    end

    def resend(message_uid)
      @client.request("POST", "/v1/messages/#{Validation.safe_segment(message_uid, 'message_uid')}/resend")
    end

    def list_scheduled
      @client.request("GET", "/v1/scheduled")
    end

    def cancel(message_uid)
      @client.request("DELETE", "/v1/messages/#{Validation.safe_segment(message_uid, 'message_uid')}/schedule")
    end
  end

  class DomainsResource < Resource
    def list; @client.request("GET", "/v1/domains"); end
    def get(domain); @client.request("GET", "/v1/domains/#{Validation.safe_domain(domain)}"); end
    def create(domain, list_unsub_mode: "off")
      @client.request("POST", "/v1/domains", body: { "domain" => Validation.safe_domain(domain), "list_unsub_mode" => list_unsub_mode })
    end
    def update(domain, params = {}); @client.request("PATCH", "/v1/domains/#{Validation.safe_domain(domain)}", body: params); end
    def verify(domain); @client.request("POST", "/v1/domains/#{Validation.safe_domain(domain)}/verify"); end
    def audit(domain); @client.request("GET", "/v1/domains/#{Validation.safe_domain(domain)}/audit"); end
    def bimi_get(domain); @client.request("GET", "/v1/domains/#{Validation.safe_domain(domain)}/bimi"); end
    def bimi_delete(domain); @client.request("DELETE", "/v1/domains/#{Validation.safe_domain(domain)}/bimi"); end
    def delete(domain); @client.request("DELETE", "/v1/domains/#{Validation.safe_domain(domain)}"); end
  end

  class ShieldResource < Resource
    def summary(domain: nil, days: nil)
      @client.request("GET", "/v1/shield/summary#{Validation.query_string(domain: domain, days: days)}")
    end
    def get_mtasts(domain); @client.request("GET", "/v1/domains/#{Validation.safe_domain(domain)}/mtasts"); end
    def save_mtasts(domain, mode:, mx_patterns:, max_age: 86_400)
      @client.request("PUT", "/v1/domains/#{Validation.safe_domain(domain)}/mtasts", body: {
        "mode" => mode, "mx_patterns" => mx_patterns, "max_age" => max_age
      })
    end
    def delete_mtasts(domain); @client.request("DELETE", "/v1/domains/#{Validation.safe_domain(domain)}/mtasts"); end
    def tlsrpt_reports(domain: nil, days: nil, limit: nil)
      @client.request("GET", "/v1/tlsrpt/reports#{Validation.query_string(domain: domain, days: days, limit: limit)}")
    end
  end

  class AdvisorResource < Resource
    def advisor(domain: nil, days: nil)
      @client.request("GET", "/v1/deliverability/advisor#{Validation.query_string(domain: domain, days: days)}")
    end
    def postmaster(domain: nil, days: nil)
      @client.request("GET", "/v1/reputation/postmaster#{Validation.query_string(domain: domain, days: days)}")
    end
    def snds(days: nil)
      @client.request("GET", "/v1/reputation/snds#{Validation.query_string(days: days)}")
    end
  end

  class TestingResource < Resource
    def audit(domain); @client.request("POST", "/v1/testing/audit", body: { "domain" => Validation.safe_domain(domain) }); end
    def validate(email); @client.request("POST", "/v1/validate", body: { "email" => email }); end
    def validate_batch(emails); @client.request("POST", "/v1/validate/batch", body: { "emails" => emails }); end
    def run_placement(params = {}); @client.request("POST", "/v1/tests/placement", body: params); end
    def list_placements(limit: nil); @client.request("GET", "/v1/tests/placement#{Validation.query_string(limit: limit)}"); end
    def get_placement(id); @client.request("GET", "/v1/tests/placement/#{Validation.safe_segment(id, 'placement id')}"); end
  end

  class TemplatesResource < Resource
    def list; @client.request("GET", "/v1/templates"); end
    def get(slug); @client.request("GET", "/v1/templates/#{Validation.safe_segment(slug, 'template slug')}"); end
    def save(params = {}); @client.request("POST", "/v1/templates", body: params); end
    def delete(slug); @client.request("DELETE", "/v1/templates/#{Validation.safe_segment(slug, 'template slug')}"); end
    def compile(params = {}); @client.request("POST", "/v1/templates/compile", body: params); end
    def list_layouts; @client.request("GET", "/v1/layouts"); end
    def get_layout(slug); @client.request("GET", "/v1/layouts/#{Validation.safe_segment(slug, 'layout slug')}"); end
    def save_layout(params = {}); @client.request("POST", "/v1/layouts", body: params); end
    def delete_layout(slug); @client.request("DELETE", "/v1/layouts/#{Validation.safe_segment(slug, 'layout slug')}"); end
    def list_topics; @client.request("GET", "/v1/topics"); end
    def save_topic(params = {}); @client.request("POST", "/v1/topics", body: params); end
    def delete_topic(slug); @client.request("DELETE", "/v1/topics/#{Validation.safe_segment(slug, 'topic slug')}"); end
    def get_preferences(email); @client.request("GET", "/v1/preferences/#{Validation.safe_segment(email, 'email')}"); end
    def update_preferences(email, params = {}); @client.request("PUT", "/v1/preferences/#{Validation.safe_segment(email, 'email')}", body: params); end
  end

  class WebhooksResource < Resource
    def list; @client.request("GET", "/v1/webhooks"); end
    def get(id); @client.request("GET", "/v1/webhooks/#{Validation.safe_int_id(id, 'webhook id')}"); end
    def create(url:, events: []); @client.request("POST", "/v1/webhooks", body: { "url" => url, "events" => events }); end
    def update(id, params = {}); @client.request("PATCH", "/v1/webhooks/#{Validation.safe_int_id(id, 'webhook id')}", body: params); end
    def delete(id); @client.request("DELETE", "/v1/webhooks/#{Validation.safe_int_id(id, 'webhook id')}"); end
    def test(id, event_type: "delivered")
      @client.request("POST", "/v1/webhooks/#{Validation.safe_int_id(id, 'webhook id')}/test", body: { "event_type" => event_type })
    end
    def list_deliveries(id, limit: nil)
      @client.request("GET", "/v1/webhooks/#{Validation.safe_int_id(id, 'webhook id')}/deliveries#{Validation.query_string(limit: limit)}")
    end
    def replay_delivery(delivery_id)
      @client.request("POST", "/v1/webhooks/deliveries/#{Validation.safe_int_id(delivery_id, 'delivery id')}/replay")
    end
    def replay_event(id, event_uid)
      @client.request("POST", "/v1/webhooks/#{Validation.safe_int_id(id, 'webhook id')}/replay-event", body: { "event_uid" => event_uid })
    end
    def verify(raw_body, timestamp, signature, secret, tolerance: 300, now: Time.now.to_i)
      WebhooksHelper.verify(raw_body, timestamp, signature, secret, tolerance: tolerance, now: now)
    end
  end

  class EventsResource < Resource
    def list(params = {}); @client.request("GET", "/v1/events#{Validation.query_string(params)}"); end
  end

  class SuppressionsResource < Resource
    def list(params = {}); @client.request("GET", "/v1/suppressions#{Validation.query_string(params)}"); end
    def add(email, reason: "manual"); @client.request("POST", "/v1/suppressions", body: { "email" => email, "reason" => reason }); end
    def remove(email); @client.request("DELETE", "/v1/suppressions/#{Validation.safe_segment(email, 'email')}"); end
  end

  class DmarcResource < Resource
    def reports(params = {}); @client.request("GET", "/v1/dmarc/reports#{Validation.query_string(params)}"); end
  end

  class SettingsResource < Resource
    def get_tracking; @client.request("GET", "/v1/settings/tracking"); end
    def update_tracking(params = {}); @client.request("PATCH", "/v1/settings/tracking", body: params); end
  end

  class ReportsResource < Resource
    def summary(params = {}); @client.request("GET", "/v1/reports/summary#{Validation.query_string(params)}"); end
    def charts(params = {}); @client.request("GET", "/v1/reports/charts#{Validation.query_string(params)}"); end
  end

  class CredentialsResource < Resource
    def list; @client.request("GET", "/v1/credentials"); end
    def create(params = {}); @client.request("POST", "/v1/credentials", body: params); end
    def revoke(id); @client.request("DELETE", "/v1/credentials/#{Validation.safe_int_id(id, 'credential id')}"); end
  end

  class InboundResource < Resource
    def list; @client.request("GET", "/v1/inbound"); end
    def set(domain, webhook_url:, enabled: true)
      @client.request("PUT", "/v1/inbound/#{Validation.safe_domain(domain)}", body: { "webhook_url" => webhook_url, "enabled" => enabled })
    end
    def delete(domain); @client.request("DELETE", "/v1/inbound/#{Validation.safe_domain(domain)}"); end
  end

  class TeamResource < Resource
    def list; @client.request("GET", "/v1/team"); end
    def invite(email:, role:, display_name: nil)
      body = { "email" => email, "role" => role }
      body["display_name"] = display_name if display_name
      @client.request("POST", "/v1/team", body: body)
    end
    def update_role(id, role); @client.request("PATCH", "/v1/team/#{Validation.safe_int_id(id, 'team member id')}", body: { "role" => role }); end
    def remove(id); @client.request("DELETE", "/v1/team/#{Validation.safe_int_id(id, 'team member id')}"); end
  end

  class Client
    attr_reader :base_url, :emails, :domains, :shield, :advisor, :testing,
                :templates, :webhooks, :events, :suppressions, :dmarc,
                :settings, :reports, :credentials, :inbound, :team

    def initialize(api_key: nil, base_url: nil, timeout: 30, allow_insecure_http: false)
      @api_key = (api_key || ENV["IMPULSEMAIL_API_KEY"] || "").to_s.strip
      raise ArgumentError, "API key is required (pass api_key: or set IMPULSEMAIL_API_KEY)" if @api_key.empty?

      raw_url = (base_url || ENV["IMPULSEMAIL_BASE_URL"] || "https://api.impulsemail.io").to_s.strip
      uri = URI.parse(raw_url)
      raise ArgumentError, "Invalid base_url" unless uri.is_a?(URI::HTTP) && uri.host && !uri.host.empty?

      if uri.scheme == "http" && !allow_insecure_http && !%w[localhost 127.0.0.1 ::1].include?(uri.host)
        raise ArgumentError, "base_url must use https:// (pass allow_insecure_http: true to override)"
      end

      clean_path = uri.path.sub(%r{/+\z}, "").sub(%r{/v1\z}, "")
      @base_url = "#{uri.scheme}://#{uri.host}#{uri.port && !([80, 443].include?(uri.port)) ? ":#{uri.port}" : ''}#{clean_path}"
      @timeout = timeout

      @emails       = EmailsResource.new(self)
      @domains      = DomainsResource.new(self)
      @shield       = ShieldResource.new(self)
      @advisor      = AdvisorResource.new(self)
      @testing      = TestingResource.new(self)
      @templates    = TemplatesResource.new(self)
      @webhooks     = WebhooksResource.new(self)
      @events       = EventsResource.new(self)
      @suppressions = SuppressionsResource.new(self)
      @dmarc        = DmarcResource.new(self)
      @settings     = SettingsResource.new(self)
      @reports      = ReportsResource.new(self)
      @credentials  = CredentialsResource.new(self)
      @inbound      = InboundResource.new(self)
      @team         = TeamResource.new(self)
    end

    def health
      request("GET", "/healthz")
    end

    def request(method, path, body: nil, headers: {})
      uri = URI.parse("#{@base_url}#{path}")
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = (uri.scheme == "https")
      http.open_timeout = @timeout
      http.read_timeout = @timeout

      req_class = {
        "GET" => Net::HTTP::Get,
        "POST" => Net::HTTP::Post,
        "PUT" => Net::HTTP::Put,
        "PATCH" => Net::HTTP::Patch,
        "DELETE" => Net::HTTP::Delete
      }.fetch(method)

      req = req_class.new(uri.request_uri)
      req["Authorization"] = "Bearer #{@api_key}"
      req["Accept"] = "application/json"
      req["User-Agent"] = "impulsemail-ruby/#{VERSION}"
      headers.each { |k, v| req[k] = v }

      unless body.nil?
        req["Content-Type"] = "application/json"
        req.body = JSON.generate(body)
      end

      res = http.request(req)
      status = res.code.to_i
      raw = res.body.to_s
      parsed = nil
      unless raw.empty?
        begin
          parsed = JSON.parse(raw)
        rescue JSON::ParserError
          parsed = nil
        end
      end

      if status >= 300 && status < 400
        raise Error.new("HTTP redirects are not allowed", status_code: status, error_code: "redirect_not_allowed")
      end

      if status < 200 || status >= 300
        err_code = (parsed.is_a?(Hash) && parsed["error"]) || "http_#{status}"
        detail = (parsed.is_a?(Hash) && (parsed["detail"] || parsed["message"])) || raw
        retry_after = res["Retry-After"] ? res["Retry-After"].to_i : nil
        raise Error.new(
          "ImpulseMail API error (#{status} #{err_code}): #{detail}",
          status_code: status,
          error_code: err_code,
          detail: detail,
          retry_after: retry_after,
          body: parsed || raw
        )
      end

      if !raw.empty? && parsed.nil?
        raise Error.new("Invalid JSON response from ImpulseMail API", status_code: status, error_code: "invalid_json", body: raw)
      end

      parsed || {}
    rescue Net::OpenTimeout, Net::ReadTimeout => e
      raise Error.new("Request timed out: #{e.message}", status_code: 0, error_code: "timeout", detail: e.message)
    end
  end
end

# frozen_string_literal: true

require "base64"
require_relative "client"

module ImpulseMail
  module ActionMailer
    # Native Rails ActionMailer delivery method backed by ImpulseMail HTTPS API (`POST /v1/send`).
    #
    # Usage in config/environments/production.rb:
    #   config.action_mailer.delivery_method = :impulsemail
    #   config.action_mailer.impulsemail_settings = {
    #     api_key: ENV.fetch("IMPULSEMAIL_API_KEY"),
    #     stream: "transactional",
    #     list_unsubscribe: false
    #   }
    class DeliveryMethod
      attr_accessor :settings

      def initialize(settings = {})
        @settings = (settings || {}).each_with_object({}) { |(k, v), acc| acc[k.to_sym] = v }
      end

      def deliver!(mail)
        client = @settings[:client] || ImpulseMail::Client.new(
          api_key: @settings[:api_key],
          base_url: @settings[:base_url],
          timeout: @settings[:timeout] || 30,
          allow_insecure_http: @settings[:allow_insecure_http] || false
        )

        payload = build_payload(mail)
        idem = extract_header(mail, "X-ImpulseMail-Idempotency-Key")
        res = client.emails.send(payload, idempotency_key: idem)
        if res.is_a?(Hash) && res["message_uid"] && mail.respond_to?(:message_id=)
          mail.message_id = res["message_uid"]
        end
        res
      end

      def build_payload(mail)
        payload = {
          "from" => format_first_address(mail, :from),
          "to" => format_addresses(mail, :to),
          "subject" => (mail.respond_to?(:subject) ? mail.subject.to_s : "")
        }

        cc = format_addresses(mail, :cc)
        payload["cc"] = cc unless cc.empty?
        bcc = format_addresses(mail, :bcc)
        payload["bcc"] = bcc unless bcc.empty?
        reply_to = format_first_address(mail, :reply_to)
        payload["reply_to"] = reply_to unless reply_to.empty?

        if mail.respond_to?(:html_part) && mail.html_part
          payload["html"] = mail.html_part.body.decoded
        elsif mail.respond_to?(:content_type) && mail.content_type.to_s.include?("text/html") && mail.respond_to?(:body)
          payload["html"] = mail.body.decoded
        end

        if mail.respond_to?(:text_part) && mail.text_part
          payload["text"] = mail.text_part.body.decoded
        elsif !payload.key?("html") && mail.respond_to?(:body)
          payload["text"] = mail.body.decoded
        end

        if mail.respond_to?(:attachments) && mail.attachments && !mail.attachments.empty?
          payload["attachments"] = mail.attachments.map do |att|
            {
              "filename" => att.filename || "attachment",
              "content" => Base64.strict_encode64(att.body.decoded),
              "content_type" => (att.mime_type || "application/octet-stream"),
              "disposition" => (att.respond_to?(:inline?) && att.inline? ? "inline" : "attachment")
            }
          end
        end

        stream = extract_header(mail, "X-ImpulseMail-Stream") || @settings[:stream]
        payload["stream"] = stream if stream && !stream.empty?

        list_unsub_hdr = extract_header(mail, "X-ImpulseMail-List-Unsubscribe")
        if list_unsub_hdr
          payload["list_unsubscribe"] = %w[1 true yes on].include?(list_unsub_hdr.downcase)
        elsif !@settings[:list_unsubscribe].nil?
          payload["list_unsubscribe"] = !!@settings[:list_unsubscribe]
        end

        payload
      end

      private

      def format_addresses(mail, field)
        return [] unless mail.respond_to?(field)

        val = mail.public_send(field)
        return [] if val.nil?

        Array(val).map(&:to_s).reject(&:empty?)
      end

      def format_first_address(mail, field)
        format_addresses(mail, field).first.to_s
      end

      def extract_header(mail, name)
        return nil unless mail.respond_to?(:header) && mail.header

        hdr = mail.header[name]
        return nil if hdr.nil?

        val = hdr.respond_to?(:value) ? hdr.value.to_s : hdr.to_s
        val.strip.empty? ? nil : val.strip
      end
    end
  end
end

# frozen_string_literal: true

module ImpulseMail
  class Error < StandardError
    attr_reader :status_code, :error_code, :detail, :retry_after, :body

    def initialize(message, status_code: 0, error_code: "unknown_error", detail: nil, retry_after: nil, body: nil)
      super(message)
      @status_code = status_code
      @error_code  = error_code
      @detail      = detail
      @retry_after = retry_after
      @body        = body
    end
  end
end

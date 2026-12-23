# frozen_string_literal: true

require_relative "lib/impulsemail/version"

Gem::Specification.new do |spec|
  spec.name          = "impulsemail"
  spec.version       = ImpulseMail::VERSION
  spec.authors       = ["Practical Objects, LLC dba Impulse Hosting"]
  spec.email         = ["support@impulsehosting.com"]

  spec.summary       = "Official zero-dependency Ruby SDK & Rails ActionMailer delivery method for ImpulseMail."
  spec.description   = "Zero-dependency Ruby client for all 73 ImpulseMail v1 HTTP API endpoints, HMAC-SHA256 webhook verification, and native Rails ActionMailer (:impulsemail) delivery method."
  spec.homepage      = "https://docs.impulsemail.io/developers/sdks"
  spec.license       = "MIT"
  spec.required_ruby_version = ">= 2.6.0"

  spec.metadata = {
    "homepage_uri"      => spec.homepage,
    "source_code_uri"   => "https://github.com/ImpulseHosting/impulsemail-ruby",
    "documentation_uri" => "https://docs.impulsemail.io/developers/sdks",
    "bug_tracker_uri"   => "https://github.com/ImpulseHosting/impulsemail-ruby/issues"
  }

  spec.files         = Dir["lib/**/*.rb", "README.md", "LICENSE"]
  spec.require_paths = ["lib"]
end

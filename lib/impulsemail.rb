# frozen_string_literal: true

require_relative "impulsemail/version"
require_relative "impulsemail/error"
require_relative "impulsemail/webhooks"
require_relative "impulsemail/client"
require_relative "impulsemail/action_mailer"

if defined?(::Rails::Railtie)
  module ImpulseMail
    class Railtie < ::Rails::Railtie
      initializer "impulsemail.add_delivery_method" do
        ActiveSupport.on_load(:action_mailer) do
          ::ActionMailer::Base.add_delivery_method(:impulsemail, ImpulseMail::ActionMailer::DeliveryMethod)
        end
      end
    end
  end
elsif defined?(::ActionMailer::Base)
  ::ActionMailer::Base.add_delivery_method(:impulsemail, ImpulseMail::ActionMailer::DeliveryMethod)
end

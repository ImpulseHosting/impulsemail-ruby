# ImpulseMail Ruby SDK & Rails ActionMailer (`impulsemail`)

Official zero-dependency Ruby SDK for all **73 ImpulseMail v1 HTTP API endpoints**, signed HMAC-SHA256 webhooks, and native **Rails `ActionMailer`** (`:impulsemail`) delivery method.

## Install

```bash
gem install impulsemail
```

Or in your `Gemfile`:

```ruby
gem "impulsemail", "~> 0.3"
```

## Rails `ActionMailer` Setup

`ImpulseMail::Railtie` auto-registers the `:impulsemail` delivery method on boot:

```ruby
# config/environments/production.rb
config.action_mailer.delivery_method = :impulsemail
config.action_mailer.impulsemail_settings = {
  api_key: ENV.fetch("IMPULSEMAIL_API_KEY"),
  stream: "transactional",
  list_unsubscribe: false
}
```

## Direct SDK Usage

```ruby
require "impulsemail"

mail = ImpulseMail::Client.new(api_key: ENV.fetch("IMPULSEMAIL_API_KEY"))

res = mail.emails.send(
  {
    from: "Acme <hello@yourdomain.com>",
    to: ["ada@example.org"],
    subject: "Welcome to Acme",
    html: "<h1>Hello Ada!</h1>",
    text: "Hello Ada!",
    stream: "transactional",
    list_unsubscribe: false,
    tags: { flow: "onboarding" }
  },
  idempotency_key: "welcome-ada"
)

puts res["message_uid"]
```

## License

MIT — Practical Objects, LLC dba Impulse Hosting

# frozen_string_literal: true

module BioPages
  # The optional email sign-up form on a page: whether it shows, what it says,
  # and the webhook each sign-up is sent to. Kept in the page's settings. The
  # webhook's signing secret is worked out from the app's secret and the page, so
  # nothing is stored; rotating it changes a counter.
  class SignupForm
    LIMITS = { "heading" => 80, "message" => 300, "button" => 30, "thanks" => 200 }.freeze
    DEFAULTS = {
      "heading" => "Stay in the loop", "message" => "Get updates by email.", "button" => "Subscribe",
      "thanks" => "Thanks! You're on the list."
    }.freeze
    SECRET_PREFIX = "whsec_"

    def initialize(page)
      @page = page
      @config = page.settings.to_h["form"].to_h
    end

    def enabled? = @config["enabled"] == true

    # heading, message, button or thanks: what the owner wrote, else the default.
    def text(key)
      self.class.clean(key, @config[key]).presence || DEFAULTS.fetch(key)
    end

    # One line, except the message, which may have line breaks (but no more than one blank line in a row).
    def self.clean(key, value)
      return value.to_s.squish unless key == "message"

      value.to_s.delete("\r").gsub(/[[:cntrl:]&&[^\n]]/, " ").gsub(/[^\S\n]+/, " ").gsub(/ ?\n ?/, "\n").gsub(/\n{3,}/, "\n\n").strip
    end

    def webhook_url = @config["webhook_url"].presence

    def secret
      version = @config["secret_version"].to_i
      key = Rails.application.key_generator.generate_key("bio-signup-webhook:#{@page.id}:#{version}", 32)
      SECRET_PREFIX + key.unpack1("H*")
    end

    # What the editor shows. The webhook and the count are for admins only.
    def as_json(admin: false)
      base = { enabled: enabled?, heading: text("heading"), message: text("message"), button: text("button"), thanks: text("thanks") }
      return base unless admin

      base.merge(webhook_url: webhook_url, webhook_secret: secret, signups_count: @page.signups.count)
    end

    # The page's settings with the form's changes applied: [settings, problem].
    # A problem leaves nothing changed.
    def self.merge(settings, input)
      form = settings.to_h["form"].to_h.dup
      input = input.to_h.stringify_keys
      LIMITS.each { |key, max| form[key] = clean(key, input[key]).first(max) if input.key?(key) }
      form["enabled"] = ActiveModel::Type::Boolean.new.cast(input["enabled"]) == true if input.key?("enabled")
      if input.key?("webhook_url")
        problem = apply_webhook(form, input["webhook_url"].to_s.strip)
        return [nil, problem] if problem
      end
      form["secret_version"] = form["secret_version"].to_i + 1 if ActiveModel::Type::Boolean.new.cast(input["rotate_secret"])
      [settings.to_h.merge("form" => form), nil]
    end

    def self.apply_webhook(form, url)
      if url.blank?
        form.delete("webhook_url")
        return
      end

      problem = WebhookDelivery.refusal(url)
      form["webhook_url"] = url unless problem
      problem
    end
    private_class_method :apply_webhook
  end
end

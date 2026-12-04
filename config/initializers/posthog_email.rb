# frozen_string_literal: true

# Registers the :posthog delivery method. Production always selects it;
# development does when POSTHOG_SECRET_KEY is set.
Rails.application.config.to_prepare do
  ActionMailer::Base.add_delivery_method :posthog, PosthogEmailDelivery
end

# frozen_string_literal: true

# Registers the :posthog delivery method. The environment files select it when
# POSTHOG_SECRET_KEY is set.
Rails.application.config.to_prepare do
  ActionMailer::Base.add_delivery_method :posthog, PosthogEmailDelivery
end

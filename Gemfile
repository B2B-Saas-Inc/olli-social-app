source "https://rubygems.org"

# Rails 8
gem "rails", ">= 8.0"
gem "pg", ">= 1.5"
gem "puma", "~> 7.2.3"

# Rails 8 Solid trifecta (no Redis required)
gem "solid_queue", ">= 1.1"
gem "solid_cache", ">= 1.0"
gem "solid_cable", ">= 3.0"

# Authentication
gem "devise", ">= 4.9"
gem "devise-jwt", ">= 0.12"
gem "omniauth", ">= 2.1"
gem "omniauth-google-oauth2", ">= 1.2"
gem "omniauth-rails_csrf_protection", "~> 1.0"

# Authorization
gem "pundit", "~> 2.4"

# API
gem "rack-cors", ">= 2.0"
gem "jsonapi-serializer", ">= 2.2"
gem "pagy", "~> 9.3"

# Security & Rate Limiting
gem "rack-attack", ">= 6.7"
gem "attr_encrypted", ">= 4.0"
# Named here so the patched release loads, not the older one built into Ruby.
gem "psych", ">= 5.5.4"

# Feature Flags (powered by PostHog — no gem needed, uses HTTP API via FeatureFlagService)

# File Storage
gem "aws-sdk-s3", ">= 1.170", require: false
gem "image_processing", ">= 1.13"
# image_processing 2.x no longer pulls this in. Active Storage needs it for image
# analysis and variants, and requires it itself, so boot doesn't depend on libvips.
gem "ruby-vips", ">= 2.2.1", require: false

# Stripe Billing
gem "stripe", "~> 13.3"

# Email is sent through PostHog's transactional API (app/services/posthog_email_delivery.rb)
gem "posthog-ruby", ">= 3.43.0", require: "posthog"
# Error tracking and log forwarding to PostHog (config/initializers/posthog.rb)
gem "posthog-rails", ">= 3.28.0"
# Loaded by posthog-rails only when log forwarding is on
gem "opentelemetry-exporter-otlp-logs", require: false
gem "opentelemetry-logs-sdk", ">= 0.6.0", require: false
gem "opentelemetry-sdk", require: false

# HTTP Client
gem "faraday", ">= 2.12"
gem "faraday-retry", ">= 2.2"

# CSV import (a bundled gem since Ruby 3.4)
gem "csv"

# Reads the IP-to-country database that Link in bio and short links use for country
gem "maxmind-db", ">= 1.2"

# RSS feed parsing
gem "feedjira", "~> 3.2"

# OAuth (for Twitter PKCE flow)
gem "oauth2", "~> 2.0"

# Environment
gem "dotenv-rails", "~> 3.1", groups: %i[development test]

# JSON
gem "oj", ">= 3.16"
gem "multi_json", ">= 1.15"

# AI Agent Framework — ruby-pi provides the agent harness (think-act-observe loop),
# multi-provider LLM abstraction, tool DSL/registry, context compaction, and
# extension hooks used by the avatar streaming pipeline.
gem "ruby-pi", "~> 0.1.6", require: "ruby_pi"
# Public holidays, for the scheduling agent (Posting::Holidays).
gem "holidays", "~> 8.8"

# Boot optimization
gem "bootsnap", require: false

# Logging
gem "lograge", "~> 0.14"

group :development, :test do
  gem "debug", platforms: %i[mri mswin mswin64 mingw x64_mingw], require: "debug/prelude"
  gem "rspec-rails", ">= 7.1"
  gem "factory_bot_rails", ">= 6.4"
  gem "faker", ">= 3.5"
  gem "rubocop", ">= 1.69", require: false
  gem "rubocop-rails", ">= 2.27", require: false
  gem "rubocop-rspec", ">= 3.3", require: false
  gem "brakeman", require: false
  gem "bundler-audit", require: false
end

group :test do
  gem "shoulda-matchers", ">= 6.4"
  gem "database_cleaner-active_record", ">= 2.2"
  gem "simplecov", require: false
  gem "webmock", ">= 3.24"
  gem "pundit-matchers", ">= 3.1"
end

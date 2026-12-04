# frozen_string_literal: true

# Flipper has been replaced by PostHog feature flags.
# This file is intentionally empty. Feature flag evaluation now goes through
# FeatureFlagService which calls the PostHog /flags endpoint.
#
# Configuration is done via environment variables:
#   POSTHOG_API_KEY — project API key (phc_...)
#   POSTHOG_PERSONAL_API_KEY — personal API key (phx_...) for management API
#   POSTHOG_PROJECT_ID — PostHog project/environment ID
#   POSTHOG_APP_HOST — defaults to https://us.posthog.com
#   POSTHOG_INGEST_HOST — ingestion and flags host, defaults to https://us.i.posthog.com

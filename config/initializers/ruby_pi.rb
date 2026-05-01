# frozen_string_literal: true

# Explicitly require ruby-pi gem so RubyPi:: constants are available
# before Rails eager-loads app/services/ai/
#
# Bundler auto-require converts gem name hyphens to "/" (ruby-pi -> ruby/pi),
# which doesn't match the gem's actual require path "ruby_pi".
require "ruby_pi"

# Wire up LLM provider API keys and logging so the RubyPi agent harness
# can authenticate against Gemini and Anthropic.  Without this block the
# gem's Configuration defaults every key to nil, which causes:
#   - Gemini:   HTTP 400 (key= in query string is blank)
#   - Anthropic: HTTP 401 (x-api-key header is empty)
# Gemini uses GOOGLE_GEMINI_API_KEY first; GEMINI_API_KEY remains as a deprecated fallback.
# Both failures surface as the generic "I wasn't able to generate a
# response" fallback in AvatarService#save_assistant_response.
RubyPi.configure do |config|
  config.gemini_api_key    = ENV["GOOGLE_GEMINI_API_KEY"].presence || ENV.fetch("GEMINI_API_KEY", nil)
  config.anthropic_api_key = ENV.fetch("ANTHROPIC_API_KEY", nil)
  config.openai_api_key    = ENV.fetch("OPENAI_API_KEY", nil)
  config.logger            = Rails.logger
end

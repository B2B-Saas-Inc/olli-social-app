# frozen_string_literal: true

module Api
  module V1
    module Admin
      class AiConfigController < BaseController
        before_action :require_superadmin!
        skip_before_action :set_current_workspace

        # GET /api/v1/admin/ai_config
        def show
          config = current_ai_config

          status = "healthy"
          begin
            status = "not_configured" unless config[:primary_api_key].present?
          rescue StandardError
            status = "unknown"
          end

          render json: {
            data: {
              primary_provider: config[:primary_provider],
              primary_model: config[:primary_model],
              primary_configured: config[:primary_api_key].present?,
              fallback_provider: config[:fallback_provider],
              fallback_model: config[:fallback_model],
              fallback_configured: config[:fallback_api_key].present?,
              fallback_enabled: config[:fallback_enabled],
              rate_limit_rpm: config[:rate_limit_rpm],
              rate_limit_tpm: config[:rate_limit_tpm],
              avatar_provider: config[:avatar_provider],
              avatar_model: config[:avatar_model],
              status: status,
              posthog_prompts_configured: PosthogPromptsService.configured?
            }
          }
        end

        # PATCH /api/v1/admin/ai_config
        def update
          updatable_keys = %w[
            primary_provider primary_model
            fallback_provider fallback_model fallback_enabled
            rate_limit_rpm rate_limit_tpm
            avatar_provider avatar_model
          ]

          changes = {}
          updatable_keys.each do |key|
            if params.key?(key)
              changes[key] = params[key]
              Rails.cache.write("ai_config:#{key}", params[key])
            end
          end

          AdminAuditLog.create!(
            admin: current_user,
            action: "update_ai_config",
            resource_type: "AiConfig",
            resource_id: "global",
            metadata: changes
          )

          render json: {
            message: "AI configuration updated.",
            data: changes
          }
        end

        PROMPT_KEYS = %w[
          system_prompt
          post_prompt
          dm_prompt
          improve_prompt
          hashtag_prompt
          avatar_prompt
        ].freeze

        DEFAULT_PROMPTS = {
          "system_prompt"    => "You are a helpful AI assistant for a B2B social media platform. Be concise, professional, and focused on helping users create effective LinkedIn content.",
          "post_prompt"      => ::Ai::CampaignGenerationService::POST_PROMPT,
          "dm_prompt"        => ::Ai::CampaignGenerationService::DM_PROMPT,
          "improve_prompt"   => "Improve the provided content to make it more engaging, clear, and impactful for a LinkedIn audience. Preserve the original intent while enhancing readability.",
          "hashtag_prompt"   => "Generate relevant, high-value hashtags for LinkedIn based on the provided content. Return a mix of broad and niche hashtags. Avoid generic or overused tags.",
          "avatar_prompt"    => "You are a personalized AI content coach. Help the user craft their unique voice and develop content strategies tailored to their industry and audience."
        }.freeze

        # GET /api/v1/admin/ai_config/prompts
        def prompts
          data = PROMPT_KEYS.each_with_object({}) do |key, h|
            posthog_value = PosthogPromptsService.get(key, fallback: nil) if PosthogPromptsService.configured?
            cached_value = Rails.cache.read("ai_prompt:#{key}")

            h[key] = {
              value: posthog_value || cached_value || DEFAULT_PROMPTS[key],
              source: if posthog_value
                        "posthog"
                      elsif cached_value
                        "custom"
                      else
                        "default"
                      end
            }
          end
          render json: { data: data, posthog_configured: PosthogPromptsService.configured? }
        end

        # PATCH /api/v1/admin/ai_config/update_prompts
        def update_prompts
          updated = {}
          PROMPT_KEYS.each do |key|
            next unless params.key?(key)
            Rails.cache.write("ai_prompt:#{key}", params[key])
            updated[key] = params[key]
          end

          AdminAuditLog.create!(
            admin: current_user,
            action: "update_ai_prompts",
            resource_type: "AiConfig",
            resource_id: "global",
            metadata: updated
          )

          render json: { message: "Prompts updated.", data: updated }
        end

        # GET /api/v1/admin/ai_config/models?provider=gemini
        def models
          provider = params[:provider].to_s
          api_key  = resolve_api_key(provider)

          model_list = case provider
          when "gemini"  then fetch_gemini_models(api_key)
          when "anthropic" then fetch_anthropic_models(api_key)
          when "openai"  then fetch_openai_models(api_key)
          else []
          end

          render json: { data: model_list }
        rescue => e
          render json: { data: [], error: e.message.truncate(200) }
        end

        # POST /api/v1/admin/ai_config/test
        def test
          config = current_ai_config
          provider = config[:primary_provider]
          model = config[:primary_model]

          start_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)

          begin
            response_text = case provider
            when "gemini"
              test_gemini(model, config[:primary_api_key])
            when "anthropic"
              test_anthropic(model, config[:primary_api_key])
            when "openai"
              test_openai(model, config[:primary_api_key])
            else
              raise "Unknown provider: #{provider}"
            end

            elapsed = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_time) * 1000).round

            render json: {
              data: {
                success: true,
                provider: provider,
                model: model,
                latency_ms: elapsed,
                response_preview: response_text.to_s.truncate(200)
              }
            }
          rescue => e
            elapsed = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_time) * 1000).round

            render json: {
              data: {
                success: false,
                provider: provider,
                model: model,
                latency_ms: elapsed,
                error: e.message.truncate(500)
              }
            }
          end
        end

        private

        def current_ai_config
          default_provider = ENV["GEMINI_API_KEY"].present? ? "gemini" : "anthropic"
          {
            primary_provider: cached_or_env("primary_provider", default_provider),
            primary_model: cached_or_env("primary_model", "gemini-2.0-flash"),
            primary_api_key: resolve_api_key(cached_or_env("primary_provider", default_provider)),
            fallback_provider: cached_or_env("fallback_provider", "anthropic"),
            fallback_model: cached_or_env("fallback_model", "claude-3-haiku-20240307"),
            fallback_api_key: resolve_api_key(cached_or_env("fallback_provider", "anthropic")),
            fallback_enabled: cached_or_env("fallback_enabled", "true") == "true",
            rate_limit_rpm: cached_or_env("rate_limit_rpm", "60").to_i,
            rate_limit_tpm: cached_or_env("rate_limit_tpm", "100000").to_i,
            avatar_provider: cached_or_env("avatar_provider", cached_or_env("primary_provider", default_provider)),
            avatar_model: cached_or_env("avatar_model", cached_or_env("primary_model", "gemini-2.0-flash"))
          }
        end

        def cached_or_env(key, default)
          Rails.cache.read("ai_config:#{key}") || default
        end

        def resolve_api_key(provider)
          case provider.to_s
          when "gemini" then ENV["GEMINI_API_KEY"]
          when "anthropic" then ENV["ANTHROPIC_API_KEY"]
          when "openai" then ENV["OPENAI_API_KEY"]
          else nil
          end
        end

        # Fetch available Gemini models using header-based authentication.
        # The API key is sent via the x-goog-api-key header instead of a
        # URL query parameter to prevent exposure in server logs.
        def fetch_gemini_models(api_key)
          return [] unless api_key.present?

          uri = URI("https://generativelanguage.googleapis.com/v1beta/models")
          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = true
          http.read_timeout = 10
          request = Net::HTTP::Get.new(uri)
          request["x-goog-api-key"] = api_key
          response = http.request(request)
          parsed = JSON.parse(response.body)
          (parsed["models"] || [])
            .select { |m| Array(m["supportedGenerationMethods"]).include?("generateContent") }
            .map { |m| m["name"].sub("models/", "") }
            .sort
        end

        def fetch_anthropic_models(api_key)
          return [] unless api_key.present?

          uri = URI("https://api.anthropic.com/v1/models")
          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = true
          http.read_timeout = 10
          request = Net::HTTP::Get.new(uri)
          request["x-api-key"] = api_key
          request["anthropic-version"] = "2023-06-01"
          response = http.request(request)
          parsed = JSON.parse(response.body)
          (parsed["data"] || []).map { |m| m["id"] }.sort
        end

        def fetch_openai_models(api_key)
          return [] unless api_key.present?

          uri = URI("https://api.openai.com/v1/models")
          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = true
          http.read_timeout = 10
          request = Net::HTTP::Get.new(uri)
          request["Authorization"] = "Bearer #{api_key}"
          response = http.request(request)
          parsed = JSON.parse(response.body)
          (parsed["data"] || [])
            .map { |m| m["id"] }
            .select { |id| id.start_with?("gpt-") }
            .sort
        end

        # Test Gemini API connectivity using header-based authentication.
        # The API key is sent via the x-goog-api-key header instead of a
        # URL query parameter to prevent exposure in server logs.
        def test_gemini(model, api_key)
          return "Not configured: GEMINI_API_KEY missing" unless api_key.present?

          uri = URI("https://generativelanguage.googleapis.com/v1beta/models/#{model}:generateContent")
          body = { contents: [{ parts: [{ text: "Reply with: OK. This is a connectivity test." }] }] }.to_json
          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = true
          http.read_timeout = 15
          request = Net::HTTP::Post.new(uri)
          request["Content-Type"] = "application/json"
          request["x-goog-api-key"] = api_key
          request.body = body
          response = http.request(request)
          parsed = JSON.parse(response.body)
          parsed.dig("candidates", 0, "content", "parts", 0, "text") || parsed.to_s.truncate(200)
        end

        def test_anthropic(model, api_key)
          return "Not configured: ANTHROPIC_API_KEY missing" unless api_key.present?

          uri = URI("https://api.anthropic.com/v1/messages")
          body = {
            model: model,
            max_tokens: 50,
            messages: [{ role: "user", content: "Reply with: OK. This is a connectivity test." }]
          }.to_json
          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = true
          http.read_timeout = 15
          request = Net::HTTP::Post.new(uri)
          request["Content-Type"] = "application/json"
          request["x-api-key"] = api_key
          request["anthropic-version"] = "2023-06-01"
          request.body = body
          response = http.request(request)
          parsed = JSON.parse(response.body)
          parsed.dig("content", 0, "text") || parsed.to_s.truncate(200)
        end

        def test_openai(model, api_key)
          return "Not configured: OPENAI_API_KEY missing" unless api_key.present?

          uri = URI("https://api.openai.com/v1/chat/completions")
          body = {
            model: model,
            max_tokens: 50,
            messages: [{ role: "user", content: "Reply with: OK. This is a connectivity test." }]
          }.to_json
          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = true
          http.read_timeout = 15
          request = Net::HTTP::Post.new(uri)
          request["Content-Type"] = "application/json"
          request["Authorization"] = "Bearer #{api_key}"
          request.body = body
          response = http.request(request)
          parsed = JSON.parse(response.body)
          parsed.dig("choices", 0, "message", "content") || parsed.to_s.truncate(200)
        end
      end
    end
  end
end


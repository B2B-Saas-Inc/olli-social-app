module Api
  module V1
    module Admin
      class AiConfigController < BaseController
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

          # Check provider/model pairs before writing the cache. Persisting a
          # model the provider cannot serve was the root cause of the
          # production 503s on /compose. Catalog models pass as is; any other
          # id is checked against the provider (Ai::ModelProbe). A refused id
          # is a 422, and one we could not check is a 503 so the admin retries.
          validation_error = validate_ai_config_params(params)
          if validation_error
            return render json: { error: "validation_failed", message: validation_error[:message] },
                          status: validation_error[:status]
          end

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

        # GET /api/v1/admin/ai_config/catalog
        # Returns the curated allowlist of (provider, model) pairs we accept.
        # Frontend uses this as the canonical source for the model dropdowns,
        # falling back to the live /admin/ai_config/models call only when this
        # endpoint is unreachable. This guarantees admins cannot save a model
        # the application would actually fail to call at runtime.
        def catalog
          render json: { data: { models: ::Ai::ModelCatalog.as_json, providers: ::Ai::ModelCatalog::PROVIDERS } }
        end

        # POST /api/v1/admin/ai_config/reset
        # Clears all ai_config:* cache keys so the application reverts to the
        # current code defaults from Ai::ModelCatalog and Ai::BaseService::PROVIDER_CONFIGS.
        # Used as a recovery affordance when stale cache values cause provider failures.
        def reset
          cleared = %w[
            primary_provider primary_model
            fallback_provider fallback_model fallback_enabled
            rate_limit_rpm rate_limit_tpm
            avatar_provider avatar_model
          ]
          cleared.each { |key| Rails.cache.delete("ai_config:#{key}") }

          AdminAuditLog.create!(
            admin: current_user,
            action: "reset_ai_config",
            resource_type: "AiConfig",
            resource_id: "global",
            metadata: { cleared_keys: cleared }
          )

          render json: { message: "AI configuration reset to defaults.", data: { cleared_keys: cleared } }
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
          "system_prompt" => "You are a helpful AI assistant for a B2B social media platform. Be concise, professional, and focused on helping users create effective LinkedIn content.",
          "post_prompt" => ::Ai::CampaignGenerationService::POST_PROMPT,
          "dm_prompt" => ::Ai::CampaignGenerationService::DM_PROMPT,
          "improve_prompt" => "Improve the provided content to make it more engaging, clear, and impactful for a LinkedIn audience. Preserve the original intent while enhancing readability.",
          "hashtag_prompt" => "Generate relevant, high-value hashtags for LinkedIn based on the provided content. Return a mix of broad and niche hashtags. Avoid generic or overused tags.",
          "avatar_prompt" => "You are a personalized AI content coach. Help the user craft their unique voice and develop content strategies tailored to their industry and audience."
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
                       when "gemini" then fetch_gemini_models(api_key)
                       when "anthropic" then fetch_anthropic_models(api_key)
                       when "openai" then fetch_openai_models(api_key)
                       else []
                       end

          render json: { data: model_list }
        rescue StandardError => e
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
          rescue StandardError => e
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
          gemini_configured = ENV["GOOGLE_GEMINI_API_KEY"].present? || ENV["GEMINI_API_KEY"].present?
          default_primary_provider  = gemini_configured ? "gemini" : "anthropic"
          default_primary_model     = ::Ai::ModelCatalog.default_model(default_primary_provider)
          default_fallback_provider = default_primary_provider == "gemini" ? "anthropic" : "gemini"
          default_fallback_model    = ::Ai::ModelCatalog.default_model(default_fallback_provider)

          # Read provider first; the fallback model default depends on which
          # provider is selected, so it must be resolved against the SAME
          # provider that's actually configured (not a hardcoded provider).
          primary_provider  = cached_or_env("primary_provider", default_primary_provider)
          primary_model     = sanitized_model(primary_provider, cached_or_env("primary_model", nil)) ||
                              ::Ai::ModelCatalog.default_model(primary_provider) ||
                              default_primary_model
          fallback_provider = cached_or_env("fallback_provider", default_fallback_provider)
          fallback_model    = sanitized_model(fallback_provider, cached_or_env("fallback_model", nil)) ||
                              ::Ai::ModelCatalog.default_model(fallback_provider) ||
                              default_fallback_model
          avatar_provider   = cached_or_env("avatar_provider", primary_provider)
          avatar_model      = sanitized_model(avatar_provider, cached_or_env("avatar_model", nil)) ||
                              ::Ai::ModelCatalog.default_model(avatar_provider) ||
                              primary_model

          {
            primary_provider: primary_provider,
            primary_model: primary_model,
            primary_api_key: resolve_api_key(primary_provider),
            fallback_provider: fallback_provider,
            fallback_model: fallback_model,
            fallback_api_key: resolve_api_key(fallback_provider),
            fallback_enabled: cached_or_env("fallback_enabled", "true") == "true",
            rate_limit_rpm: cached_or_env("rate_limit_rpm", "60").to_i,
            rate_limit_tpm: cached_or_env("rate_limit_tpm", "100000").to_i,
            avatar_provider: avatar_provider,
            avatar_model: avatar_model
          }
        end

        # Returns the cached model only if it can belong to the provider; else
        # nil so the caller falls through to a fresh default. Protects against a
        # saved model left under the wrong provider.
        def sanitized_model(provider, model)
          return nil if model.blank?
          return nil unless ::Ai::ModelCatalog.usable?(provider: provider, model: model)

          model
        end

        # Validates only the keys present in the payload. Unknown keys are
        # ignored (the calling action filters by an allowlist). Returns
        # { message:, status: } for the first problem, or nil if everything passes.
        def validate_ai_config_params(params)
          providers_to_check = {
            "primary_provider" => "primary_model",
            "fallback_provider" => "fallback_model",
            "avatar_provider" => "avatar_model"
          }

          providers_to_check.each do |provider_key, model_key|
            provider_value = params[provider_key].presence
            model_value    = params[model_key].presence

            if provider_value && !::Ai::ModelCatalog.provider_supported?(provider_value)
              return { message: "#{provider_key}=#{provider_value.inspect} is not a supported provider. " \
                                "Allowed: #{::Ai::ModelCatalog::PROVIDERS.join(", ")}.",
                       status: :unprocessable_content }
            end

            # When the model changes (or the provider changes without an explicit
            # new model), check the resulting (provider, model) pair so we never
            # persist a non-callable id.
            next unless model_value

            effective_provider = provider_value || cached_or_env(provider_key, nil)
            error = model_error(model_key, effective_provider, model_value)
            return error if error
          end

          nil
        end

        def model_error(model_key, provider, model)
          provider = provider.to_s
          return nil if ::Ai::ModelCatalog.allowed?(provider: provider, model: model)
          # The form sends every field on each save; an id already saved was checked then.
          return nil if model == cached_or_env(model_key, nil)

          unless ::Ai::ModelCatalog.well_formed?(provider: provider, model: model)
            return { message: "#{model_key}=#{model.inspect} is not a #{provider} model id.", status: :unprocessable_content }
          end

          result = ::Ai::ModelProbe.call(provider: provider, model: model)
          return nil if result.ok?

          { message: result.message, status: result.not_found? ? :unprocessable_content : :service_unavailable }
        end

        def cached_or_env(key, default)
          Rails.cache.read("ai_config:#{key}") || default
        end

        def resolve_api_key(provider)
          case provider.to_s
          when "gemini" then ENV.fetch("GEMINI_API_KEY", nil)
          when "anthropic" then ENV.fetch("ANTHROPIC_API_KEY", nil)
          when "openai" then ENV.fetch("OPENAI_API_KEY", nil)
          end
        end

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

          # Same endpoint and reasoning settings as Ai::OpenaiService, so a
          # passing test means the model accepts the requests the app sends.
          uri = URI("https://api.openai.com/v1/responses")
          body = {
            model: model,
            input: "Reply with: OK. This is a connectivity test.",
            max_output_tokens: ::Ai::OpenaiService::REASONING_HEADROOM_TOKENS,
            reasoning: { effort: ::Ai::OpenaiService::REASONING_EFFORT },
            store: false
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
          text = Array(parsed["output"]).flat_map { |item| Array(item["content"]) }.filter_map { |part| part["text"] }.join
          text.presence || parsed.to_s.truncate(200)
        end
      end
    end
  end
end

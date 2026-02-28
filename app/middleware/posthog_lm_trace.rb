# frozen_string_literal: true

class PosthogLmTrace
  AI_PATH_PATTERN = %r{/ai/}i

  def initialize(app)
    @app = app
  end

  def call(env)
    start_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    status, headers, response = @app.call(env)

    # Only trace AI endpoints
    if env["PATH_INFO"]&.match?(AI_PATH_PATTERN) && headers["X-AI-Feature"].present?
      duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_time) * 1000).round

      ai_feature = headers["X-AI-Feature"]
      ai_model = headers["X-AI-Model"]
      input_tokens = headers["X-AI-Input-Tokens"]&.to_i
      output_tokens = headers["X-AI-Output-Tokens"]&.to_i
      user_id = headers["X-User-Id"] || env["HTTP_X_USER_ID"] || "anonymous"
      workspace_id = headers["X-Workspace-Id"]

      PosthogEventJob.perform_later(
        distinct_id: user_id.to_s,
        event: "$ai_generation",
        properties: {
          "$ai_model" => ai_model,
          "$ai_input_tokens" => input_tokens,
          "$ai_output_tokens" => output_tokens,
          "$ai_latency" => duration_ms,
          "feature" => ai_feature,
          "workspace_id" => workspace_id,
          "$lib" => "olli-rails"
        },
        timestamp: Time.current.iso8601
      )

      # Clean up custom response headers (don't expose to client)
      headers.delete("X-AI-Feature")
      headers.delete("X-AI-Model")
      headers.delete("X-AI-Input-Tokens")
      headers.delete("X-AI-Output-Tokens")
      headers.delete("X-User-Id")
      headers.delete("X-Workspace-Id")
    end

    [status, headers, response]
  rescue StandardError => e
    Rails.logger.error("[PosthogLmTrace] Middleware error: #{e.message}")
    # Never break the request pipeline due to tracing errors
    [status, headers, response] if status
  end
end

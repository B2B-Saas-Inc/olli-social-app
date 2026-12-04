# frozen_string_literal: true

module Ai
  class SocialAuditService < BaseService
    def audit_profile(linkedin_profile:, workspace:, user:)
      feature = "social_audit"
      check_quota!(workspace: workspace, feature: feature)
      Ai::Observability.start_trace(user: user, workspace: workspace, feature: feature)

      prompt = <<~PROMPT
        Analyze the following LinkedIn profile information and provide a comprehensive social presence audit.

        Profile Information:
        #{linkedin_profile.to_json}

        Evaluate the profile on these dimensions:
        1. Headline effectiveness (is it compelling and keyword-rich?)
        2. Summary/About section quality
        3. Experience descriptions (achievement-oriented vs. task-oriented)
        4. Skills and endorsements relevance
        5. Content activity and engagement patterns
        6. Network quality indicators
        7. Personal branding consistency
        8. SEO optimization for LinkedIn search

        Return a JSON object with:
        - "score": integer 0-100 representing overall profile strength
        - "recommendations": array of 5-8 specific, actionable improvements
        - "strengths": array of 3-5 things the profile does well
      PROMPT

      schema = {
        type: "object",
        properties: {
          score: { type: "integer" },
          recommendations: { type: "array", items: { type: "string" } },
          strengths: { type: "array", items: { type: "string" } }
        }
      }

      result = with_fallback do |service|
        service.generate_json(prompt: prompt, schema: schema)
      end

      input_tokens = estimate_tokens(prompt)
      output_tokens = estimate_tokens(result.to_json)
      log_usage(
        user: user,
        workspace: workspace,
        feature: feature,
        input_tokens: input_tokens,
        output_tokens: output_tokens
      )

      {
        score: result["score"].to_i.clamp(0, 100),
        recommendations: Array(result["recommendations"]),
        strengths: Array(result["strengths"])
      }
    end
  end
end

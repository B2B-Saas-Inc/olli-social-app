# frozen_string_literal: true

module Automations
  # Writes the post (spec 7.1 step 3) from the campaign, using its prompts in
  # turn or its first prompt only. The prompt is given the item's title, link
  # and summary, the same way Compose writes from a campaign.
  class Writer
    class Failed < StandardError; end

    def initialize(automation)
      @automation = automation
    end

    # The agent run that wrote the post; none here (see AgentWriter).
    def agent_run = nil

    # The prompt the next run uses, or nil when the campaign has none.
    def next_prompt
      prompts = @automation.prompts.to_a
      return if prompts.empty?
      return prompts.first if @automation.prompt_mode == "first"

      prompts[@automation.prompt_cursor % prompts.size]
    end

    # Returns [content, prompt]. advance: move a rotating automation to its next prompt.
    def call(source, advance: true)
      prompt = next_prompt
      content = generate(source, prompt)
      raise Failed, "The campaign returned no post." if content.blank?

      @automation.increment!(:prompt_cursor) if advance && prompt && @automation.prompt_mode == "rotate"
      [with_link(content, source.url), prompt]
    end

    private

    def generate(source, prompt)
      result = ::Ai::CampaignGenerationService.new.generate_for_campaign(
        campaign: @automation.campaign, snippet_body: source.brief, is_dm: false, platform: platform,
        user: @automation.created_by, workspace: @automation.workspace,
        prompt_instructions: [prompt&.body, prompt&.instructions].compact_blank.join("\n\n").presence
      )
      Array(result[:recommendations]).first&.dig("content").to_s.strip
    end

    # Written for the first account's network; each network still gets its own
    # limits when it is posted.
    def platform
      @automation.social_accounts.first&.platform || "linkedin"
    end

    def with_link(content, url)
      return content if url.blank? || content.include?(url)

      "#{content}\n\n#{url}"
    end
  end
end

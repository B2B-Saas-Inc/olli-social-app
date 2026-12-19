# frozen_string_literal: true

module Automations
  # Step 3 when an automation's writer is "agents": the platform writer agent
  # writes the post as the automation's creator, for the first chosen network
  # it can write for, from the item and the campaign, with the workspace's
  # notes. Its best candidate is the post; the run is kept on the draft with
  # the others and their scores. The runner holds every such post for an
  # admin (Automation#holds_for_approval?).
  class AgentWriter
    attr_reader :agent_run

    def initialize(automation)
      @automation = automation
      @workspace = automation.workspace
    end

    # Returns [content, nil], like Writer#call. advance has no use here: the
    # agent doesn't rotate prompts.
    def call(source, advance: true) # rubocop:disable Lint/UnusedMethodArgument
      platform = @automation.agent_platform
      raise Writer::Failed, "Agents write for #{Platforms.names} only. Choose one of those accounts." unless platform

      problem = ::Agents::Control.reason(::Agents::PlatformWriter.agent_name, @workspace)
      raise Writer::Failed, problem if problem

      [best(write(source, platform)), nil]
    rescue ::Agents::Halted, ::Agents::BudgetExceeded, ::UsageEnforcementService::QuotaExceededError => e
      raise Writer::Failed, e.message
    end

    private

    def write(source, platform)
      author = @automation.created_by
      goal = goal_for(source)
      notes = ::ContextStore::Pack.new(workspace: @workspace, author: author, brief: goal, platform: platform).call.text
      @agent_run = ::Agents::PlatformWriter.run(
        workspace: @workspace, user: author, trigger: "event",
        input: { "platform" => platform, "author_id" => author.id, "goal" => goal, "notes" => notes,
                 "sources" => [{ "url" => source.url, "text" => source.brief }.compact_blank],
                 "direction" => ("End the post with this link: #{source.url}" if source.url.present?) }.compact
      )
    end

    def goal_for(source)
      campaign = @automation.campaign
      [
        "Post about this item: #{source.title}",
        ("It is for the campaign \"#{campaign.title}\". #{campaign.description}".strip if campaign)
      ].compact.join("\n")
    end

    def best(run)
      raise Writer::Failed, "The writer agent didn't finish: #{run.error}".truncate(500) unless run.status == "succeeded"

      question = run.output["needs_detail"]
      raise Writer::Failed, "The writer agent needs a detail it won't invent: #{question}".truncate(500) if question

      run.output["candidates"].first["text"]
    end
  end
end

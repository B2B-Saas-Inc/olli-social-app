# frozen_string_literal: true

require "ruby_pi"

module Ai
  # The avatar's way into Olli's agents, for workspaces where they are on
  # (Agents::Control): it hands posts for the writers' networks (Platforms) to
  # the orchestrator instead of writing them, says how a run went, and proposes what the person tells it
  # about the company as context notes an admin approves. Included in
  # AvatarToolRegistry, which provides @workspace and @user.
  #
  # Guardrails, in code: the avatar writes as the person it talks to and no one
  # else; it sees saved drafts, never the writers' candidates; nothing it starts
  # is scheduled or published; its notes wait for approval.
  module AvatarAgentTools
    DELEGATE = "write_posts_with_agents"
    NOTE_KINDS = %w[fact rule product audience].freeze

    # The run a recorded write_posts_with_agents call started, if any.
    # +tool_result+ is a stored RubyPi::Tools::Result hash.
    def self.started_run_id(tool_result)
      value = tool_result.is_a?(Hash) ? tool_result.with_indifferent_access[:value] : nil
      value.is_a?(Hash) ? value.with_indifferent_access[:agent_run_id] : nil
    end

    private

    # Whether this chat may use the agents. Schema listings (no workspace)
    # describe every tool.
    def agents_on?
      return true if @workspace.nil?
      return @agents_on unless @agents_on.nil?

      @agents_on = ::Agents::Control.reason(::Agents::Orchestrator.agent_name, @workspace).nil?
    end

    # generate_content refuses the networks the writer agents cover, so the
    # avatar can't write around them.
    def agents_write?(platform)
      @workspace.present? && agents_on? && ::Platforms.supported.include?(platform.to_s)
    end

    def agent_tools
      return [] unless agents_on?

      [delegate_tool, agent_run_tool, context_note_tool]
    end

    def delegate_tool
      ::RubyPi::Tool.define(
        name: DELEGATE,
        description: "Hand a request for #{::Platforms.names(connector: "or")} posts to Olli's writer agents, " \
                     "who draft one post per " \
                     "network in the user's voice. Each draft waits for its author to approve it before anything " \
                     "is scheduled. Can add an image made in Studio to every draft (image: freeform for a graphic " \
                     "Olli designs for the post, template to fill a Studio template; one AI request each; needs " \
                     "the Team plan). Offer the image when Instagram is among the networks, since it needs one. " \
                     "Returns needs_detail with a question when the request lacks a concrete detail.",
        category: :content,
        parameters: ::RubyPi::Schema.object(
          goal: ::RubyPi::Schema.string(
            "What the posts are about, in the user's words, with every concrete detail they gave " \
            "(what happened, numbers, examples, their view)", required: true
          ),
          platforms: ::RubyPi::Schema.array(description: "Networks to write for", required: true,
                                            items: ::RubyPi::Schema.string("Network",
                                                                           enum: ::Platforms.supported)),
          sources: ::RubyPi::Schema.array(description: "Links or pasted text the posts may draw on (at most 5)",
                                          items: ::RubyPi::Schema.string("A URL, or text the user gave")),
          angle: ::RubyPi::Schema.string("An angle every post takes, only if the user asked for one"),
          campaign_id: ::RubyPi::Schema.string("UUID of a campaign the drafts belong to"),
          image: ::RubyPi::Schema.string("An image for every draft, only if the user wants one: freeform (Olli " \
                                         "designs it) or template (fills image_template_id)",
                                         enum: ::Agents::Brief::IMAGE_MODES),
          image_template_id: ::RubyPi::Schema.string("UUID of a ready Studio template (see get_studio_templates), " \
                                                     "when image is template"),
          no_more_detail: ::RubyPi::Schema.boolean(
            "true only after the user has said they have no more detail to add"
          )
        )
      ) { |args| agent_delegation.write_posts(args) }
    end

    def agent_run_tool
      ::RubyPi::Tool.define(
        name: "get_agent_run",
        description: "How a writer agents run the user started is going: its status, the drafts it saved " \
                     "with their text, and any detail a writer asked for. Without run_id, the user's latest run.",
        category: :content,
        parameters: ::RubyPi::Schema.object(
          run_id: ::RubyPi::Schema.string("UUID of the run, from write_posts_with_agents")
        )
      ) { |args| agent_delegation.run_report(args[:run_id]) }
    end

    def context_note_tool
      ::RubyPi::Tool.define(
        name: "propose_context_note",
        description: "Propose a lasting fact about the company for every agent to use: what it sells, who it " \
                     "serves, a rule such as something it never says. Only with the user's yes. A workspace " \
                     "admin approves it under Settings, What Olli knows, before agents use it.",
        category: :workspace,
        parameters: ::RubyPi::Schema.object(
          kind: ::RubyPi::Schema.string("fact: about the company; rule: what to do or never do; product: " \
                                        "something it sells; audience: who it writes for",
                                        enum: NOTE_KINDS, required: true),
          body: ::RubyPi::Schema.string("The note, one or two plain sentences in the user's terms", required: true),
          title: ::RubyPi::Schema.string("A short label")
        )
      ) { |args| agent_delegation.propose_note(args) }
    end

    def agent_delegation
      @agent_delegation ||= AgentDelegation.new(workspace: @workspace, user: @user)
    end
  end
end

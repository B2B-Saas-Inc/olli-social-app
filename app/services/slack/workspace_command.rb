# frozen_string_literal: true

module Slack
  # `/olli workspace`: shows which olli workspace a channel acts in, or links the
  # channel to the one named. Only someone who connected olli for a workspace may
  # link a channel to it.
  class WorkspaceCommand
    def initialize(team, channel_id:, slack_user_id:)
      @team = team
      @channel_id = channel_id
      @slack_user_id = slack_user_id
    end

    # The text to answer with.
    def call(name)
      return summary if name.blank?

      workspace = @team.workspace_named(name)
      return "No connected olli workspace is called `#{name}`. #{@team.choices}" unless workspace

      link(workspace)
    end

    private

    def summary
      connection = @team.destination(@channel_id)
      return @team.unrouted_message unless connection

      "`/olli` commands in this channel act in #{connection.integration.workspace.name}. #{@team.choices}"
    end

    def link(workspace)
      connection = @team.connection_made_by(@slack_user_id, workspace)
      return "Only someone who connected olli to Slack for #{workspace.name} can link a channel to it." unless connection
      return connection.refusal if connection.refusal

      @team.link(@channel_id, workspace)
      "This channel is now linked to #{workspace.name}. `/olli` commands here act in that workspace."
    end
  end
end

# frozen_string_literal: true

module Slack
  # A Slack team as olli sees it. The workspaces of one owner make up an olli
  # organization, and one organization holds a team. While several of its
  # workspaces are connected, a request acts in the one its channel is linked to.
  class Team
    HELD_ELSEWHERE = "This Slack workspace is already connected to another olli organization. " \
                     "Disconnect it there first. Only workspaces with the same owner can share it."

    # Nil when no connection names the team.
    def self.find(team_id)
      return if team_id.blank?

      integrations = Integration.where(platform: "slack", status: :active)
                                .where("platform_settings->>'team_id' = ?", team_id.to_s)
                                .includes(:user, :workspace)
                                .order(:connected_at, :created_at)
                                .to_a
      new(team_id.to_s, integrations) if integrations.any?
    end

    # Runs the block, which saves a connection of this workspace to the team,
    # unless another organization holds the team. The lock makes two sign-ins
    # to one team take turns.
    def self.claim(team_id, workspace)
      Integration.transaction do
        # The lock returns void, which Active Record cannot read as a value.
        Integration.connection.exec_query("SELECT 1 FROM pg_advisory_xact_lock(hashtext($1))", "Slack team lock",
                                          ["slack_team:#{team_id}"])
        holder = find(team_id)
        raise ::Social::PublishError, HELD_ELSEWHERE if holder && holder.owner_id != workspace.owner_id

        yield
      end
    end

    attr_reader :id, :owner_id

    # The organization of the earliest connection holds the team. Connections
    # another organization saved before that was enforced are left out.
    def initialize(id, integrations)
      @id = id
      @owner_id = integrations.first.workspace.owner_id
      @integrations = integrations.select { |i| i.workspace.owner_id == @owner_id }
    end

    # One connection for each connected workspace.
    def connections
      @connections ||= @integrations.group_by(&:workspace_id).values.map { |rows| preferred(rows) }
    end

    def shared?
      connections.many?
    end

    def connection_in(workspace_id)
      connections.find { |c| c.integration.workspace_id == workspace_id }
    end

    # The connection of the workspace this channel acts in. Nil when the team
    # cannot tell: the channel is linked to a workspace that is no longer
    # connected, or it is not linked and several workspaces are.
    def destination(channel_id)
      linked = linked_workspace_id(channel_id)
      return connection_in(linked) if linked

      connections.first unless shared?
    end

    # As #destination, with a connection that refuses where that has none, so a
    # request never falls back to some other workspace.
    def connection_for(channel_id)
      destination(channel_id) || refusing(unrouted_message)
    end

    # A connection that may not act. Its integration only carries the bot token,
    # for telling Slack why.
    def refusing(message)
      Connection.new(connections.first.integration, refusal: message)
    end

    # The workspace with this slug, or with this name when only one has it.
    def workspace_named(text)
      wanted = text.downcase
      named = workspaces.select { |w| w.name.downcase == wanted }

      workspaces.find { |w| w.slug.downcase == wanted } || (named.first if named.one?)
    end

    # The connection this Slack user made to the workspace; nil when they made none.
    def connection_made_by(slack_user_id, workspace)
      return if slack_user_id.blank?

      own = @integrations.select do |i|
        i.workspace_id == workspace.id && i.platform_settings["authed_user_id"] == slack_user_id
      end
      preferred(own) if own.any?
    end

    def link(channel_id, workspace)
      SlackChannelLink.upsert({ team_id: id, channel_id: channel_id, workspace_id: workspace.id },
                              unique_by: %i[team_id channel_id])
    end

    def choices
      list = workspaces.map { |w| "#{w.name} (`#{w.slug}`)" }.join(", ")

      "Connected workspaces: #{list}. Link this channel with `/olli workspace <name>`."
    end

    def unrouted_message
      "olli can't tell which workspace this channel is for, so it did nothing. #{choices}"
    end

    private

    def workspaces
      connections.map { |c| c.integration.workspace }
    end

    # Of one workspace's connections, the earliest that may act, so a colleague's
    # own connection covers for a member who lost access.
    def preferred(integrations)
      candidates = integrations.map { |i| Connection.new(i) }
      candidates.find { |c| c.refusal.nil? } || candidates.first
    end

    # A link a former holder of the team left behind is ignored.
    def linked_workspace_id(channel_id)
      return if channel_id.blank?

      SlackChannelLink.joins(:workspace)
                      .where(workspaces: { owner_id: owner_id })
                      .find_by(team_id: id, channel_id: channel_id)
                      &.workspace_id
    end
  end
end

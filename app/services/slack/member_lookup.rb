# frozen_string_literal: true

module Slack
  # Finds the olli member behind a Slack user who clicked something. Slack gives
  # the clicker's id; users.info gives that person's email, and
  # users.lookupByEmail must give the same id back for the member with that
  # email, so a profile email that does not belong to the clicker maps no one.
  # Both need users:read.email, which the app already asks for. Answers are
  # cached for a while so repeated clicks make no calls.
  class MemberLookup
    TTL = 12.hours

    def initialize(integration, workspace)
      @integration = integration
      @workspace = workspace
    end

    # The active member, or nil.
    def call(slack_user_id)
      return if slack_user_id.blank?

      user_id = Rails.cache.fetch(cache_key(slack_user_id), expires_in: TTL, skip_nil: true) { resolve(slack_user_id) }
      return unless user_id

      membership = @workspace.workspace_memberships.active_members.includes(:user).find_by(user_id: user_id)
      membership&.user unless membership&.user&.disabled_at?
    end

    private

    def resolve(slack_user_id)
      client = ApiClient.new(@integration)
      email = client.get("users.info", params: { user: slack_user_id }).dig("user", "profile", "email")
      return if email.blank?

      member = @workspace.members.find_by(email: email.downcase)
      return unless member

      found = client.get("users.lookupByEmail", params: { email: member.email }).dig("user", "id")
      member.id if found == slack_user_id
    rescue ApiClient::SlackApiError, Faraday::Error, JSON::ParserError => e
      Rails.logger.warn("[Slack::MemberLookup] #{e.class}")
      nil
    end

    def cache_key(slack_user_id)
      "slack_member:#{@integration.platform_settings["team_id"]}:#{@workspace.id}:#{slack_user_id}"
    end
  end
end

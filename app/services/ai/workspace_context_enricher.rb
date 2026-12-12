# frozen_string_literal: true

module Ai
  # WorkspaceContextEnricher — Builds rich workspace context for injection into
  # the avatar agent's system prompt via the RubyPi transform_context hook.
  #
  # Called once per agent run; the result is stored in agent state.user_data
  # and injected into the system prompt before the first LLM call.
  #
  # Context sections injected:
  # - Workspace identity (name, industry, company size, time zone)
  # - Current user identity and role
  # - Brand voice guidelines (from workspace settings or writing samples)
  # - User-specific AI instructions
  # - Active campaigns (titles + status)
  # - ICP summary (configured ideal customer profiles)
  # - Recent activity summary (drafts created in last 7 days)
  #
  # All context fetching is nil-safe — individual section failures are rescued
  # and logged rather than crashing the entire context build.
  class WorkspaceContextEnricher
    # @param user [User] the current authenticated user
    # @param workspace [Workspace] the active workspace
    def initialize(user:, workspace:)
      @user = user
      @workspace = workspace
    end

    # Returns a formatted string for injection into the system prompt.
    # Each section is separated by double newlines for readability.
    # Sections that have no data are omitted entirely.
    #
    # @return [String] formatted context block
    def build_context
      sections = [
        workspace_section,
        user_section,
        brand_voice_section,
        ai_instructions_section,
        active_campaigns_section,
        icp_section,
        recent_activity_section,
        feed_section,
        next_action_section
      ].compact

      sections.join("\n\n")
    end

    private

    # Workspace identity: name, industry, and company size.
    # These fields come directly from the workspace record.
    #
    # @return [String]
    def workspace_section
      <<~TEXT.strip
        ## Workspace
        Name: #{@workspace.name}
        Industry: #{@workspace.industry || "Not specified"}
        Company Size: #{@workspace.company_size || "Not specified"}
        Time Zone: #{@workspace.tz.tzinfo.name} (local time now #{Time.current.in_time_zone(@workspace.tz).strftime("%a %-d %b %H:%M")})
      TEXT
    rescue StandardError => e
      Rails.logger.warn("[WorkspaceContextEnricher] workspace_section failed: #{e.message}")
      nil
    end

    # Feed items waiting for approval (spec 13.2), so the avatar can bring them
    # up without a tool call. Admins see every waiting item; members their own.
    # Nothing when the Feed module is off or nothing waits.
    #
    # @return [String, nil]
    def feed_section
      waiting = @workspace.feed_items.pending
      admin = FeedItemPolicy.new(@user, FeedItem.new(workspace: @workspace)).approve?
      waiting = waiting.where(submitted_by_id: @user.id) unless admin
      count = waiting.count
      return if count.zero?
      return if FeatureFlagService.flags_for(workspace: @workspace, user: @user)["feed"] != true

      whose = admin ? "waiting for approval" : "of your clips waiting for an admin"
      "## Feed\nOpen approvals: #{count} #{count == 1 ? "item" : "items"} #{whose} (get_feed_approvals lists them)."
    rescue StandardError => e
      Rails.logger.warn("[WorkspaceContextEnricher] feed_section failed: #{e.message}")
      nil
    end

    # The person's top next action (spec 9.3, 13.2), so the avatar can suggest
    # it without a tool call. Nothing when the Goals module is off or there is
    # nothing to do.
    #
    # @return [String, nil]
    def next_action_section
      return if FeatureFlagService.flags_for(workspace: @workspace, user: @user)["goals"] != true

      action = ::Goals::NextActions.new(@workspace, @user).call(limit: 1).first
      return unless action

      "## Next for you\nTop next action: #{action[:title]}. #{action[:reason]} (get_my_next_actions lists more)."
    rescue StandardError => e
      Rails.logger.warn("[WorkspaceContextEnricher] next_action_section failed: #{e.message}")
      nil
    end

    # Current user identity: display name (or email prefix) and workspace role.
    # Role is resolved through the WorkspaceMembership join record.
    #
    # @return [String]
    def user_section
      role = @user.role_in(@workspace) || "member"

      <<~TEXT.strip
        ## Current User
        Name: #{@user.full_name}
        Role: #{role}
        Job Title: #{@user.job_title || "Not specified"}
      TEXT
    rescue StandardError => e
      Rails.logger.warn("[WorkspaceContextEnricher] user_section failed: #{e.message}")
      nil
    end

    # Brand voice guidelines sourced from workspace settings jsonb.
    # Falls back to a summary of writing samples if no explicit brand_voice is set.
    # Omitted when no brand voice data is available.
    #
    # @return [String, nil]
    def brand_voice_section
      # First check workspace.settings for an explicit brand_voice key
      voice = @workspace.settings&.dig("brand_voice")

      # Fall back to writing samples as a proxy for brand voice
      if voice.blank?
        samples = WritingSample.where(workspace_id: @workspace.id).limit(3)
        return nil if samples.empty?

        sample_summaries = samples.map { |s| "- #{s.title} (#{s.platform || "general"})" }.join("\n")
        return <<~TEXT.strip
          ## Brand Voice
          No explicit brand voice configured. Writing samples available:
          #{sample_summaries}
        TEXT
      end

      <<~TEXT.strip
        ## Brand Voice
        #{voice}
      TEXT
    rescue StandardError => e
      Rails.logger.warn("[WorkspaceContextEnricher] brand_voice_section failed: #{e.message}")
      nil
    end

    # User-specific AI instructions stored in the users table.
    # These let individual users customize how the avatar responds to them.
    # Omitted when no instructions are configured.
    #
    # @return [String, nil]
    def ai_instructions_section
      instructions = @user.ai_instructions
      return nil if instructions.blank?

      <<~TEXT.strip
        ## User AI Instructions
        #{instructions}
      TEXT
    rescue StandardError => e
      Rails.logger.warn("[WorkspaceContextEnricher] ai_instructions_section failed: #{e.message}")
      nil
    end

    # Active campaigns: lists up to 5 active campaigns with their titles and purposes.
    # Omitted when there are no active campaigns.
    #
    # @return [String, nil]
    def active_campaigns_section
      campaigns = @workspace.campaigns.active_campaigns.limit(5)
      return nil if campaigns.empty?

      campaign_lines = campaigns.map do |c|
        line = "- #{c.title}"
        line += " (#{c.purpose})" if c.purpose.present?
        line += " [#{c.start_date} - #{c.end_date}]" if c.start_date.present?
        line
      end

      <<~TEXT.strip
        ## Active Campaigns
        #{campaign_lines.join("\n")}
      TEXT
    rescue StandardError => e
      Rails.logger.warn("[WorkspaceContextEnricher] active_campaigns_section failed: #{e.message}")
      nil
    end

    # ICP summary: lists configured Ideal Customer Profiles by name and description.
    # Helps the avatar tailor content recommendations to target audiences.
    # Omitted when no ICPs are configured.
    #
    # @return [String, nil]
    def icp_section
      icps = @workspace.icps.limit(5)
      return nil if icps.empty?

      icp_lines = icps.map do |icp|
        line = "- #{icp.name}"
        line += ": #{icp.description.truncate(100)}" if icp.description.present?
        line
      end

      <<~TEXT.strip
        ## Ideal Customer Profiles
        #{icp_lines.join("\n")}
      TEXT
    rescue StandardError => e
      Rails.logger.warn("[WorkspaceContextEnricher] icp_section failed: #{e.message}")
      nil
    end

    # Recent activity: counts drafts and scheduled events from the last 7 days.
    # Gives the avatar awareness of current workspace momentum.
    #
    # @return [String]
    def recent_activity_section
      recent_drafts = @workspace.drafts.where("created_at > ?", 7.days.ago).count
      upcoming_events = @workspace.calendar_events.where("scheduled_for > ?", Time.current).count
      active_members = @workspace.active_member_count

      <<~TEXT.strip
        ## Recent Activity
        #{recent_drafts} drafts created in the last 7 days
        #{upcoming_events} upcoming scheduled posts
        #{active_members} active team members
      TEXT
    rescue StandardError => e
      Rails.logger.warn("[WorkspaceContextEnricher] recent_activity_section failed: #{e.message}")
      nil
    end
  end
end

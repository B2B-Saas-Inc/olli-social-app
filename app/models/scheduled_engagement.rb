# frozen_string_literal: true

class ScheduledEngagement < ApplicationRecord
  belongs_to :calendar_event
  belongs_to :actor, class_name: "SocialAccount", optional: true # null after disconnect/deletion

  scope :due, (lambda do
    joins(:calendar_event)
      .where(status: "pending", calendar_events: { status: :published })
      .where.not(calendar_events: { external_post_id: [nil, ""] })
      .where("calendar_events.published_at + scheduled_engagements.delay_minutes * interval '1 minute' <= ?", Time.current)
  end)

  def self.actions_for(actor)
    scopes = Array(actor.integration.scopes)
    case actor.platform
    when "linkedin"
      role = actor.account_type == "organization" ? "organization" : "member"
      actions = []
      actions.push("like", "comment") if scopes.include?("w_#{role}_social_feed")
      actions << "repost" if scopes.include?("w_#{role}_social")
      actions & ENV.fetch("SCHEDULED_LINKEDIN_ACTIONS", "").split(",")
    when "twitter" then scopes.include?("tweet.write") ? %w[comment repost] : []
    when "facebook" then scopes.include?("pages_manage_engagement") ? ["comment"] : []
    when "instagram" then scopes.include?("instagram_manage_comments") ? ["comment"] : []
    else []
    end
  end

  def permitted?
    event = calendar_event
    target = event.social_account
    return false unless target && actor && target.platform == actor.platform && actor.workspace_id == event.workspace_id
    return false unless actor.connected? && actor.usable_by?(event.user) && !event.workspace.suspended?
    return false unless self.class.actions_for(actor).include?(kind)

    case actor.platform
    when "facebook", "instagram" then actor.id == target.id
    when "twitter"
      handle = Regexp.escape(actor.handle.to_s.delete_prefix("@"))
      actor.id == target.id || (handle.present? && event.content.to_s.match?(/(?<!\w)@#{handle}(?!\w)/i))
    else true
    end
  end
end

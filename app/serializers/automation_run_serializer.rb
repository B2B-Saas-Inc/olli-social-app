# frozen_string_literal: true

# One automation run: what it made, or the step that failed and why (spec 7.2).
class AutomationRunSerializer
  include JSONAPI::Serializer

  set_type :automation_run
  attributes :automation_id, :test, :status, :title, :rss_feed_item_id, :feed_item_id, :studio_render_id, :draft_id,
             :calendar_event_ids, :scheduled_for, :failed_step, :error, :created_at, :finished_at

  attribute :outcome, &:outcome

  attribute :failed_step_name do |run|
    AutomationRun::STEPS[run.failed_step]
  end

  attribute :platforms do |run|
    SocialAccount.where(id: run.calendar_events.select(:social_account_id)).distinct.pluck(:platform)
  end

  attribute :image_asset_id do |run|
    run.studio_render&.asset_id
  end
end

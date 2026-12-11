# frozen_string_literal: true

# One pass of an automation over one RSS item or webhook body (spec 7.4, 11.4):
# what it made, or the step that failed and why.
class AutomationRun < ApplicationRecord
  include WorkspaceScoped

  STATUSES = %w[running scheduled held drafted failed].freeze
  # The steps of spec 7.1, numbered as the form numbers them.
  STEPS = { 1 => "When", 2 => "Make an image", 3 => "Write the post", 4 => "Attach the image", 5 => "Schedule it" }.freeze
  # A repeat with the same Idempotency-Key or url within this time returns the first run.
  IDEMPOTENCY_WINDOW = 24.hours

  belongs_to :automation
  belongs_to :rss_feed_item, optional: true
  belongs_to :feed_item, optional: true
  belongs_to :studio_render, optional: true
  belongs_to :draft, optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :failed_step, inclusion: { in: STEPS.keys }, allow_nil: true

  scope :newest_first, -> { order(created_at: :desc) }
  scope :real, -> { where(test: false) }
  scope :this_month, ->(tz) { where(created_at: Time.current.in_time_zone(tz).beginning_of_month..) }

  def failed? = status == "failed"
  def finished? = status != "running"

  def calendar_events = CalendarEvent.where(id: calendar_event_ids)

  # A short line for the Recent runs column: what it produced or why it failed.
  def outcome
    case status
    when "failed" then "Stopped at step #{failed_step} (#{STEPS[failed_step]}): #{error}"
    when "scheduled" then scheduled_for ? "Scheduled for #{scheduled_for.utc.iso8601}" : "Posted"
    when "held" then "Waiting for approval in Drafts"
    when "drafted" then test ? "Test: saved as a draft, nothing scheduled" : "Saved as a draft: #{error}"
    else "Running"
    end
  end
end

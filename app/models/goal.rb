# frozen_string_literal: true

# A personal goal (spec 9.1, 11.10, D3): only its owner can read or change it,
# and meeting it earns no points. Progress is worked out when read
# (Goals::Progress); nothing about it is stored.
class Goal < ApplicationRecord
  KINDS = %w[publish_posts join_amplifications reach_impressions].freeze
  PERIODS = %w[week month].freeze
  MAX_TARGET = { "publish_posts" => 100, "join_amplifications" => 100, "reach_impressions" => 10_000_000 }.freeze
  MAX_ACTIVE = 10

  belongs_to :workspace
  belongs_to :user

  scope :active, -> { where(archived_at: nil) }
  scope :for_person, ->(workspace, user) { where(workspace_id: workspace.id, user_id: user.id) }

  validate :kind_and_period_known
  validates :target, numericality: { only_integer: true, greater_than: 0 }
  validate :target_within_reason
  validate :reach_is_monthly
  validate :room_for_another, on: :create

  # "Publish 2 posts a week", "Join 1 amplification a month",
  # "Reach 250 impressions in December".
  def sentence(at: Time.current)
    case kind
    when "publish_posts" then "Publish #{count_of(target, "post")} a #{period}"
    when "join_amplifications" then "Join #{count_of(target, "amplification")} a #{period}"
    else "Reach #{target.to_fs(:delimited)} impressions in #{at.in_time_zone(workspace.tz).strftime("%B")}"
    end
  end

  def archive!
    update!(archived_at: Time.current)
  end

  private

  def kind_and_period_known
    errors.add(:kind, "must be publish_posts, join_amplifications or reach_impressions") unless KINDS.include?(kind)
    errors.add(:period, "must be week or month") unless PERIODS.include?(period)
  end

  def count_of(number, noun)
    "#{number.to_fs(:delimited)} #{number == 1 ? noun : noun.pluralize}"
  end

  def target_within_reason
    max = MAX_TARGET[kind]
    errors.add(:target, "can be at most #{max.to_fs(:delimited)}") if max && target.to_i > max
  end

  def reach_is_monthly
    errors.add(:period, "must be month for an impressions goal") if kind == "reach_impressions" && period != "month"
  end

  def room_for_another
    return unless workspace && user && Goal.for_person(workspace, user).active.count >= MAX_ACTIVE

    errors.add(:base, "You can have up to #{MAX_ACTIVE} goals. Remove one to add another.")
  end
end

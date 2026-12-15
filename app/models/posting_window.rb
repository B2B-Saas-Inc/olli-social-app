# frozen_string_literal: true

# A stretch of the day when posts may go out (spec 8.1, 11.6). Times are
# wall-clock minutes in the workspace's time zone, so a daylight-saving change
# never moves them. Windows do not cross midnight.
class PostingWindow < ApplicationRecord
  TIMING_MODES = %w[fixed_times spread].freeze
  DAY_NAMES = %w[Mon Tue Wed Thu Fri Sat Sun].freeze
  STEP = 15
  MAX_POSTS = 20

  belongs_to :workspace
  belongs_to :team, optional: true

  validates :name, presence: true, length: { maximum: 60 }
  validates :start_minute, :end_minute, numericality: { only_integer: true, in: 0..1439 }
  validates :timing_mode, inclusion: { in: TIMING_MODES }
  validates :max_posts, numericality: { only_integer: true, in: 1..MAX_POSTS }, if: :spread?
  validates :min_gap_minutes, numericality: { only_integer: true, in: 0..720 }, allow_nil: true
  validate :end_after_start
  validate :known_values

  before_validation :tidy

  scope :ordered, -> { order(:start_minute, :position, :created_at) }

  def spread? = timing_mode == "spread"

  # Whether the window applies on this weekday (0 = Monday).
  def on?(weekday) = days.include?(weekday)

  def covers?(minute) = minute >= start_minute && minute < end_minute

  # Whether a person may post in it: everyone, the window's team, or an admin.
  def open_to?(user)
    team_id.nil? || user.superadmin? || user.admin_of?(workspace) || team.team_memberships.exists?(user_id: user.id)
  end

  # The set times that fall inside the window, in order.
  def times_inside = fixed_times.select { |minute| covers?(minute) }.sort

  # Non-blocking problems to show under the editor (8.3), with the overlapping windows.
  def warnings
    list = overlapping.map do |other|
      { code: "overlap", window_id: other.id,
        message: "This overlaps #{other.name}. Where two windows overlap, the one that starts first takes the post." }
    end
    if !spread? && fixed_times.any? { |minute| !covers?(minute) }
      list << { code: "time_outside_hours", message: "A set time falls outside these hours and is ignored." }
    end
    list << { code: "no_platforms", message: "No network can post in this window yet." } if platforms.empty?
    list << { code: "no_days", message: "This window is not on any day, so it offers no slots." } if days.empty?
    list
  end

  def overlapping
    workspace.posting_windows.where.not(id: id).select do |other|
      other.days.intersect?(days) && other.start_minute < end_minute && start_minute < other.end_minute
    end
  end

  # One sentence for the list (8.3), for example "9 AM to 12 PM, Mon to Fri.
  # Posts go out at 9:30 AM and 11:00 AM on LinkedIn, X and Facebook, from anyone."
  def sentence
    timing = if spread?
               gap = min_gap_minutes.to_i.positive? ? ", at least #{min_gap_minutes} minutes apart" : ""
               "Up to #{max_posts} #{max_posts == 1 ? "post" : "posts"}#{gap}"
             elsif times_inside.any?
               "Posts go out at #{PostingWindow.sentence_list(times_inside.map { |minute| PostingWindow.clock(minute, minutes: true) })}"
             else
               "No set times yet"
             end
    networks = platforms.any? ? " on #{PostingWindow.sentence_list(platforms.map { |platform| PostingWindow.network_name(platform) })}" : ""
    who = team ? "from the #{team.name} team only" : "from anyone"
    "#{PostingWindow.clock(start_minute)} to #{PostingWindow.clock(end_minute)}, #{day_range}. #{timing}#{networks}, #{who}."
  end

  def day_range
    return "no days" if days.empty?

    sorted = days.sort
    runs = sorted.slice_when { |a, b| b != a + 1 }.to_a
    runs.map { |run| run.size > 2 ? "#{DAY_NAMES[run.first]} to #{DAY_NAMES[run.last]}" : run.map { |d| DAY_NAMES[d] }.join(", ") }.join(", ")
  end

  # "9 AM", or with minutes: "9:30 AM". 720 is "12 PM".
  def self.clock(minute, minutes: false)
    hour, min = minute.divmod(60)
    suffix = hour < 12 ? "AM" : "PM"
    shown = hour % 12
    shown = 12 if shown.zero?
    minutes || min.positive? ? format("%<h>d:%<m>02d %<s>s", h: shown, m: min, s: suffix) : "#{shown} #{suffix}"
  end

  def self.network_name(platform)
    { "twitter" => "X", "linkedin" => "LinkedIn", "youtube" => "YouTube" }.fetch(platform, platform.to_s.titleize)
  end

  def self.sentence_list(items)
    items.size <= 2 ? items.join(" and ") : "#{items[0..-2].join(", ")} and #{items.last}"
  end

  private

  def tidy
    self.days = Array(days).map(&:to_i).grep(0..6).uniq.sort
    self.fixed_times = Array(fixed_times).map(&:to_i).uniq.sort
    self.platforms = Array(platforms).map(&:to_s).uniq
  end

  def end_after_start
    errors.add(:base, "The end time is not after the start time.") if start_minute && end_minute && end_minute <= start_minute
  end

  def known_values
    errors.add(:platforms, "include a network Olli does not post to") if (platforms - SocialAccount::PLATFORMS).any?
    errors.add(:fixed_times, "must be minutes after midnight") if fixed_times.any? { |minute| !minute.between?(0, 1439) }
    errors.add(:team, "is not in this workspace") if team && team.workspace_id != workspace_id
  end
end

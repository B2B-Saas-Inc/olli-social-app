# frozen_string_literal: true

class NotificationPreference < ApplicationRecord
  belongs_to :user
  belongs_to :workspace

  DEFAULT_PREFERENCES = {
    "amplification" => { "in_app" => true, "slack" => true, "email" => true },
    "campaign" => { "in_app" => true, "slack" => false, "email" => true },
    "support" => { "in_app" => true, "slack" => false, "email" => true },
    "calendar" => { "in_app" => true, "slack" => true, "email" => false },
    "system" => { "in_app" => true, "slack" => false, "email" => false }
  }.freeze

  VALID_CATEGORIES = %w[amplification campaign support calendar system].freeze
  VALID_CHANNELS = %w[in_app slack email].freeze

  validates :user_id, uniqueness: { scope: :workspace_id }
  validate :validate_preferences_structure

  # Find or create preferences for a user+workspace pair with defaults
  def self.for(user, workspace)
    find_or_create_by!(user: user, workspace: workspace) do |pref|
      pref.preferences = DEFAULT_PREFERENCES.deep_dup
    end
  end

  # Whether this user wants this notification type by this channel, read at
  # send time. Does not create a row: a user with none gets the defaults.
  def self.channel_enabled_for?(user, workspace, notification_type, channel)
    pref = find_by(user: user, workspace: workspace) || new(preferences: DEFAULT_PREFERENCES)
    pref.channel_enabled?(notification_type, channel)
  end

  # Maps a notification type (e.g. "amplification_request") to its preference
  # category.
  def self.category_for(notification_type)
    case notification_type.to_s
    when /\Aamplification/ then "amplification"
    when /\Acampaign/ then "campaign"
    when /\Asupport/, /\Aticket/ then "support"
    when /\Acalendar/, /\Acontent/ then "calendar"
    else "system"
    end
  end

  # Check if a specific channel is enabled for a notification type. A channel
  # the user never set follows the category's default.
  def channel_enabled?(notification_type, channel)
    category = self.class.category_for(notification_type)
    value = preferences&.dig(category, channel.to_s)
    value = DEFAULT_PREFERENCES.dig(category, channel.to_s) if value.nil?
    value.nil? || value
  end

  # Merges a partial or full update over the stored settings. Unknown
  # categories and channels, stored or sent, are dropped so they cannot block
  # a save; values are cast to booleans.
  def update_preferences(new_prefs)
    merged = DEFAULT_PREFERENCES.deep_merge(sanitize_preferences(preferences))
                                .deep_merge(sanitize_preferences(new_prefs))
    update(preferences: merged)
  end

  private

  def sanitize_preferences(prefs)
    prefs = prefs.to_unsafe_h if prefs.respond_to?(:to_unsafe_h)
    return {} unless prefs.is_a?(Hash)

    sanitized = {}
    prefs.each do |category, channels|
      next unless VALID_CATEGORIES.include?(category.to_s)
      next unless channels.is_a?(Hash)

      sanitized[category.to_s] = {}
      channels.each do |channel, enabled|
        next unless VALID_CHANNELS.include?(channel.to_s)

        sanitized[category.to_s][channel.to_s] = ActiveModel::Type::Boolean.new.cast(enabled)
      end
    end
    sanitized
  end

  def validate_preferences_structure
    return if preferences.blank?

    unless preferences.is_a?(Hash)
      errors.add(:preferences, "must be a hash")
      return
    end

    preferences.each do |category, channels|
      unless VALID_CATEGORIES.include?(category.to_s)
        errors.add(:preferences, "contains invalid category: #{category}")
        next
      end
      unless channels.is_a?(Hash)
        errors.add(:preferences, "category #{category} must contain channel settings")
        next
      end
      channels.each_key do |channel|
        errors.add(:preferences, "contains invalid channel: #{channel} in #{category}") unless VALID_CHANNELS.include?(channel.to_s)
      end
    end
  end
end

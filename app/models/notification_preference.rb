# frozen_string_literal: true

class NotificationPreference < ApplicationRecord
  belongs_to :user
  belongs_to :workspace

  DEFAULT_PREFERENCES = {
    "amplification" => { "in_app" => true, "slack" => true, "email" => true },
    "campaign" => { "in_app" => true, "slack" => false, "email" => false },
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

  # Check if a specific channel is enabled for a notification type
  # Maps notification_type strings (e.g. "amplification_request") to preference categories
  def channel_enabled?(notification_type, channel)
    category = resolve_category(notification_type.to_s)
    value = preferences&.dig(category, channel.to_s)
    # Default to true if preference not explicitly set
    value.nil? ? true : value
  end

  # Bulk update preferences from a hash
  def update_preferences(new_prefs)
    merged = (preferences || DEFAULT_PREFERENCES.deep_dup).deep_merge(sanitize_preferences(new_prefs))
    update(preferences: merged)
  end

  private

  def resolve_category(notification_type)
    case notification_type
    when /\Aamplification/
      "amplification"
    when /\Acampaign/
      "campaign"
    when /\Asupport/, /\Aticket/
      "support"
    when /\Acalendar/, /\Acontent/
      "calendar"
    when /\Ainvitation/, /\Asystem/, /\Abilling/, /\Amention/
      "system"
    else
      "system"
    end
  end

  def sanitize_preferences(prefs)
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
        unless VALID_CHANNELS.include?(channel.to_s)
          errors.add(:preferences, "contains invalid channel: #{channel} in #{category}")
        end
      end
    end
  end
end

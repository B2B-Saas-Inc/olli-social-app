# frozen_string_literal: true

# Strips HTML tags from user-supplied text fields before persistence.
#
# Include this concern in any model that stores user-supplied text and
# declare which attributes should be sanitized:
#
#   class Draft < ApplicationRecord
#     include TextSanitizable
#     sanitize_fields :content, :title
#   end
#
# When HTML tags are stripped, a warning is logged with the model class,
# attribute name, and record ID (if persisted). This aids security
# monitoring without blocking the save.
#
# Uses ActionView::Helpers::SanitizeHelper under the hood (the same
# sanitizer Rails uses in views), configured to strip ALL tags.
module TextSanitizable
  extend ActiveSupport::Concern

  included do
    # Class-level registry of fields to sanitize.
    class_attribute :_sanitizable_fields, default: []

    before_validation :sanitize_text_fields
  end

  class_methods do
    # Declare one or more attribute names that should have HTML tags stripped.
    #
    # @param fields [Array<Symbol>] attribute names to sanitize
    def sanitize_fields(*fields)
      self._sanitizable_fields = fields.map(&:to_sym)
    end
  end

  private

  # Strip HTML tags from every declared sanitizable field.
  # Only modifies the value if tags were actually present.
  def sanitize_text_fields
    self.class._sanitizable_fields.each do |field|
      raw_value = self[field]
      next if raw_value.blank?
      next unless raw_value.is_a?(String)

      # Strip all HTML tags using the Rails full sanitizer
      sanitized = ActionController::Base.helpers.strip_tags(raw_value)

      # Normalise whitespace that tag removal may leave behind
      sanitized = sanitized.gsub(/\s+/, " ").strip

      if sanitized != raw_value
        Rails.logger.warn(
          "[TextSanitizable] Stripped HTML from #{self.class.name}##{field}" \
          "#{persisted? ? " (id=#{id})" : " (new record)"}"
        )
        self[field] = sanitized
      end
    end
  end
end

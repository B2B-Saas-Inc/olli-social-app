# frozen_string_literal: true

class FeatureFlagOverride < ApplicationRecord
  belongs_to :workspace

  validates :flag_name, presence: true
  validates :workspace_id, uniqueness: { scope: :flag_name, message: "already has an override for this flag" }

  scope :for_flag, ->(flag_name) { where(flag_name: flag_name) }
  scope :enabled, -> { where(enabled: true) }
  scope :disabled, -> { where(enabled: false) }
end


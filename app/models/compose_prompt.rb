# frozen_string_literal: true

class ComposePrompt < ApplicationRecord
  belongs_to :workspace, optional: true
  belongs_to :campaign, optional: true
  belongs_to :created_by, class_name: "User", optional: true

  enum :category, {
    thought_leadership: "thought_leadership",
    storytelling: "storytelling",
    engagement: "engagement",
    educational: "educational",
    product: "product",
    custom: "custom"
  }

  validates :title, presence: true, length: { maximum: 100 }
  validates :body, presence: true
  validates :category, presence: true

  scope :system_prompts, -> { where(is_system: true) }
  scope :for_workspace, ->(ws_id) { where(workspace_id: ws_id) }
  scope :by_position, -> { order(:position, :created_at) }
  scope :for_campaign, ->(campaign_id) { where(campaign_id: campaign_id) }
  scope :general, -> { where(campaign_id: nil) }
end

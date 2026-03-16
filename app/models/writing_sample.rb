# frozen_string_literal: true

class WritingSample < ApplicationRecord
  belongs_to :user
  belongs_to :workspace

  validates :title, presence: true, length: { maximum: 100 }
  validates :content, presence: true, length: { maximum: 5000 }
  validates :platform, inclusion: { in: %w[linkedin twitter x other] }, allow_blank: true

  scope :for_user_in_workspace, ->(user_id, ws_id) { where(user_id: user_id, workspace_id: ws_id) }
end

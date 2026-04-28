# frozen_string_literal: true

class Draft < ApplicationRecord
  include WorkspaceScoped
  include Auditable
  include TextSanitizable

  # Sanitize user-supplied text fields to strip HTML tags before persistence.
  sanitize_fields :content, :title

  belongs_to :user
  belongs_to :campaign, optional: true
  belongs_to :integration, optional: true

  has_one_attached :image

  # Enums
  enum :platform, { linkedin: 0, twitter: 1, facebook: 2, instagram: 3 }, prefix: true
  enum :status, { draft: 0, scheduled: 1, publishing: 2, published: 3, failed: 4, archived: 5 }, prefix: true

  # Validations
  validates :content, presence: true
  validates :platform, presence: true

  # Scopes
  scope :recent, -> { order(updated_at: :desc) }
  scope :scheduled_before, ->(time) { where("scheduled_for <= ?", time) }
  scope :ready_to_publish, -> { where(status: :scheduled).scheduled_before(Time.current) }
end

# frozen_string_literal: true

class AiConversation < ApplicationRecord
  include Auditable

  belongs_to :workspace
  belongs_to :user

  has_many :ai_messages, dependent: :destroy

  # Validations
  validates :status, presence: true, inclusion: { in: %w[active archived deleted] }

  # Scopes
  scope :active, -> { where(status: "active") }
  scope :archived, -> { where(status: "archived") }
  scope :for_workspace, ->(workspace_id) { where(workspace_id: workspace_id) }
  scope :for_user, ->(user_id) { where(user_id: user_id) }
  scope :recent, -> { order(updated_at: :desc) }
  scope :older_than, ->(date) { where("updated_at < ?", date) }

  # Methods
  def archive!
    update!(status: "archived")
  end

  def soft_delete!
    update!(status: "deleted")
  end

  def message_count
    ai_messages.count
  end

  def last_message
    ai_messages.order(created_at: :desc).first
  end

  def generate_title_from_first_message!
    first_msg = ai_messages.where(role: "user").order(:created_at).first
    return unless first_msg

    # Truncate first message to create a title
    generated = first_msg.content.to_s.truncate(80, omission: "...")
    update!(title: generated)
  end
end


# frozen_string_literal: true

class AiMessage < ApplicationRecord
  belongs_to :ai_conversation

  # Validations
  validates :role, presence: true, inclusion: { in: %w[user assistant tool] }
  validates :content, presence: true, if: -> { role != "tool" }
  validates :tool_name, presence: true, if: -> { role == "tool" }

  # Scopes
  scope :by_role, ->(role) { where(role: role) }
  scope :chronological, -> { order(created_at: :asc) }
  scope :recent, -> { order(created_at: :desc) }

  # Callbacks
  after_create :touch_conversation

  # Methods
  def user_message?
    role == "user"
  end

  def assistant_message?
    role == "assistant"
  end

  def tool_message?
    role == "tool"
  end

  def total_tokens
    (input_tokens || 0) + (output_tokens || 0)
  end

  private

  def touch_conversation
    ai_conversation.touch
  end
end


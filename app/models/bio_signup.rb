# frozen_string_literal: true

# Someone who left their name and email on a Link in bio page. The page's owner
# downloads the list, and may have each one sent to a webhook.
class BioSignup < ApplicationRecord
  include WorkspaceScoped

  MAX_NAME = 100
  MAX_EMAIL = 254
  # A page keeps this many; past it the form says it is full, so one page can't
  # grow without limit.
  MAX_PER_PAGE = 10_000
  EMAIL_FORMAT = /\A[^@\s,;<>"()\[\]\\]+@[^@\s,;<>"()\[\]\\]+\.[^@\s,;<>"()\[\]\\]{2,}\z/
  WEBHOOK_STATUSES = %w[pending delivered failed].freeze

  belongs_to :bio_page, inverse_of: :signups

  before_validation :clean

  validates :name, presence: true, length: { maximum: MAX_NAME }
  validates :email, presence: true, length: { maximum: MAX_EMAIL }, format: { with: EMAIL_FORMAT, allow_blank: true }
  validates :webhook_status, inclusion: { in: WEBHOOK_STATUSES }, allow_nil: true

  scope :newest, -> { order(created_at: :desc, id: :desc) }

  private

  def clean
    self.name = name.to_s.gsub(/[[:cntrl:]]/, " ").squish.first(MAX_NAME + 1)
    self.email = email.to_s.strip.downcase.first(MAX_EMAIL + 1)
  end
end

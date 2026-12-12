# frozen_string_literal: true

# A link to one post's preview that opens without signing in. The token is the
# only thing that names the post; revoking the link stops it at once.
class PostPreviewLink < ApplicationRecord
  include WorkspaceScoped

  TOKEN_BYTES = 24
  VIEW_TOUCH_INTERVAL = 1.minute

  belongs_to :calendar_event
  belongs_to :created_by, class_name: "User", optional: true

  validates :token, presence: true, uniqueness: true
  before_validation { self.token ||= SecureRandom.urlsafe_base64(TOKEN_BYTES) }

  scope :active, -> { where(revoked_at: nil) }

  # The link anyone may open for this post, made if there is none.
  def self.active_for(event, created_by: nil)
    event.post_preview_links.active.first || event.post_preview_links.create!(workspace_id: event.workspace_id, created_by: created_by)
  rescue ActiveRecord::RecordNotUnique
    event.post_preview_links.active.first!
  end

  # The open link behind a token, or nil.
  def self.open(token)
    token = token.to_s
    return if token.blank? || token.length > 128

    active.includes(:calendar_event).find_by(token: token)
  end

  def revoke!
    update!(revoked_at: Time.current)
  end

  def url
    base = ENV["APP_URL"].presence || ENV.fetch("FRONTEND_URL", "https://app.ollisocial.com")
    "#{base.chomp("/")}/p/#{token}"
  end

  # Notes a view, at most once a minute.
  def record_view!
    return if last_viewed_at && last_viewed_at > VIEW_TOUCH_INTERVAL.ago

    update_column(:last_viewed_at, Time.current) # -- a view is not an edit
  end
end

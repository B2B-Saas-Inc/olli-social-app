# frozen_string_literal: true

# A short link made for one link in one post on one network. It redirects to
# target_url: the link as written, with the workspace's UTM parameters.
class ShortLink < ApplicationRecord
  include WorkspaceScoped

  belongs_to :calendar_event, optional: true
  belongs_to :short_link_domain, optional: true
  belongs_to :bio_item, optional: true
  has_many :clicks, class_name: "ShortLinkClick", dependent: :delete_all

  validates :host, :code, :destination_url, :target_url, :network, presence: true
  validates :code, format: { with: /\A[A-Za-z0-9]+\z/ }

  scope :enabled, -> { where(disabled_at: nil) }

  def url
    "https://#{host}/#{code}"
  end

  def disabled?
    disabled_at.present?
  end

  def disable!(reason)
    update!(disabled_at: Time.current, disabled_reason: reason.to_s.first(200))
  end
end

# frozen_string_literal: true

# A URL in a customer's system that Olli calls when something happens to one of
# the workspace's posts. Each call is signed with the endpoint's secret.
class WebhookEndpoint < ApplicationRecord
  include WorkspaceScoped

  EVENTS = %w[post.published post.failed].freeze
  MAX_PER_WORKSPACE = 10
  SECRET_PREFIX = "whsec_"
  # Names that reach the host's own network even though they are not addresses.
  INTERNAL_SUFFIXES = %w[.local .localhost .internal .lan .home .corp].freeze

  has_many :deliveries, class_name: "WebhookDelivery", dependent: :destroy

  attr_encrypted :secret, key: Integration::ENCRYPTION_KEY, algorithm: "aes-256-gcm"

  before_validation :generate_secret, on: :create

  validates :url, presence: true, length: { maximum: 2048 }
  validates :secret, presence: true
  validates :events, presence: true
  validate :events_are_known
  validate :url_is_public_https
  validate :workspace_limit, on: :create

  scope :active, -> { where(active: true) }
  scope :subscribed_to, ->(event) { where("? = ANY(events)", event) }

  # The secret as it was generated, until the record is reloaded. It is only
  # ever shown in the response that creates the endpoint.
  def revealed_secret
    secret if previously_new_record?
  end

  def self.url_problem(value)
    uri = URI.parse(value.to_s)
    return "must be an https URL" unless uri.is_a?(URI::HTTPS) && uri.host.present?
    return "must not contain credentials" if uri.userinfo.present?

    host = uri.host.downcase.delete_prefix("[").delete_suffix("]")
    "must not point at a private or local address" if !Rails.env.local? && internal_host?(host)
  rescue URI::InvalidURIError
    "is not a valid URL"
  end

  def self.internal_host?(host)
    return true if host == "localhost" || INTERNAL_SUFFIXES.any? { |suffix| host.end_with?(suffix) }
    return true unless host.include?(".") || host.include?(":")

    ip = IPAddr.new(host)
    ip.private? || ip.loopback? || ip.link_local? || SsrfGuard::BLOCKED_CIDRS.any? { |cidr| cidr.include?(ip) }
  rescue IPAddr::InvalidAddressError
    false
  end

  private

  def generate_secret
    self.secret = "#{SECRET_PREFIX}#{SecureRandom.hex(32)}" if secret.blank?
  end

  def events_are_known
    unknown = Array(events) - EVENTS
    errors.add(:events, "contains unknown events: #{unknown.join(", ")}") if unknown.any?
  end

  def url_is_public_https
    problem = self.class.url_problem(url)
    errors.add(:url, problem) if problem && url.present?
  end

  def workspace_limit
    return unless workspace_id && WebhookEndpoint.where(workspace_id: workspace_id).count >= MAX_PER_WORKSPACE

    errors.add(:base, "A workspace can have at most #{MAX_PER_WORKSPACE} webhook endpoints")
  end
end

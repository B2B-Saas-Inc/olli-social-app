# frozen_string_literal: true

# A workspace's own domain, proven with a TXT record and pointed at Olli with a
# CNAME, then given a certificate by Fly. It has one purpose: short links, on a
# domain such as go.brand.com, or the root of the workspace's Link in bio page,
# on one such as bio.brand.com. The two are set up and listed separately.
class ShortLinkDomain < ApplicationRecord
  include WorkspaceScoped

  # Fly's hostname for the API app, which customers point their CNAME at.
  CNAME_TARGET = "olli-social-api.fly.dev"
  TXT_PREFIX = "_olli-verify"
  HOSTNAME = /\A(?=.{4,253}\z)(?:(?!-)[a-z0-9-]{1,63}(?<!-)\.){2,}[a-z]{2,63}\z/

  # retired: removed by an admin while posts still link to it, so it keeps
  # serving those links and gets no new ones.
  enum :status, { pending_dns: "pending_dns", pending_certificate: "pending_certificate", active: "active",
                  failed: "failed", retired: "retired" }, prefix: true

  enum :purpose, { short_links: "short_links", bio_page: "bio_page" }, prefix: true

  has_many :short_links, dependent: :restrict_with_error
  has_one :bio_page, dependent: :nullify

  before_validation :normalize_hostname
  before_validation :generate_token, on: :create

  validates :hostname, presence: true, uniqueness: { case_sensitive: false }
  validates :verification_token, presence: true
  validate :hostname_is_a_subdomain
  validate :purpose_cannot_change, on: :update

  scope :serving, -> { where(status: %w[active retired]) }

  def txt_name
    "#{TXT_PREFIX}.#{hostname}"
  end

  def dns_records
    [
      { type: "CNAME", name: hostname, value: CNAME_TARGET },
      { type: "TXT", name: txt_name, value: verification_token }
    ]
  end

  private

  def normalize_hostname
    self.hostname = hostname.to_s.strip.downcase.delete_prefix("https://").delete_prefix("http://").delete_suffix("/").presence
  end

  def generate_token
    self.verification_token ||= "olli-verify-#{SecureRandom.hex(16)}"
  end

  # An apex domain can't hold a CNAME, and Olli's own hosts aren't anyone's.
  def hostname_is_a_subdomain
    return if hostname.blank?
    return errors.add(:hostname, "must be a subdomain such as #{purpose_bio_page? ? "bio" : "go"}.yourbrand.com") unless hostname.match?(HOSTNAME)

    olli = [ShortLinks::Config.default_host, BioPages::Config.domain, "ollisocial.com", "olli.social", "fly.dev"].compact
    errors.add(:hostname, "belongs to Olli") if olli.any? { |own| hostname == own || hostname.end_with?(".#{own}") }
  end

  # A domain with links or a page on it can't become the other kind.
  def purpose_cannot_change
    errors.add(:purpose, "can't be changed") if purpose_changed?
  end
end

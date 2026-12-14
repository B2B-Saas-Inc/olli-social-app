# frozen_string_literal: true

# A page a workspace puts in its social profiles, at <BIO_PAGE_DOMAIN>/<handle>,
# or at the root of the workspace's own short-link domain on the Team plan.
class BioPage < ApplicationRecord
  include WorkspaceScoped

  STATUSES = %w[draft published disabled].freeze
  SHAPES = %w[rounded pill square].freeze
  MAX_NAME = 60
  MAX_BIO = 300

  belongs_to :workspace_membership, optional: true
  belongs_to :short_link_domain, optional: true
  belongs_to :avatar_asset, class_name: "Asset", optional: true
  has_many :items, -> { order(:position, :created_at) }, class_name: "BioItem", dependent: :destroy, inverse_of: :bio_page
  has_many :views, class_name: "BioPageView", dependent: :delete_all
  has_many :reports, class_name: "BioPageReport", dependent: :delete_all
  has_many :signups, class_name: "BioSignup", dependent: :delete_all, inverse_of: :bio_page

  enum :status, STATUSES.index_with(&:itself), prefix: true

  before_validation :normalize_handle
  before_validation :clean_text
  before_update :remember_old_handle, if: :will_save_change_to_handle?
  # A page that moves to its own domain needs its links on that domain.
  after_save -> { BioPages::LinkSync.new(self).call }, if: :saved_change_to_short_link_domain_id?

  validates :handle, presence: true
  validates :display_name, length: { maximum: MAX_NAME }
  validates :bio, length: { maximum: MAX_BIO }
  validate :handle_is_allowed, if: :will_save_change_to_handle?
  validate :theme_is_known
  validate :domain_belongs_to_workspace

  scope :live, -> { status_published.where(disabled_at: nil) }

  def theme_preset
    BioPages::Themes.preset_name(theme["preset"])
  end

  def theme_shape
    SHAPES.include?(theme["shape"]) ? theme["shape"] : "rounded"
  end

  def theme_button_style
    BioPages::Themes.button_style_name(theme["button_style"])
  end

  def theme_icon_style
    BioPages::Icons.style_name(theme["icon_style"])
  end

  # The company logo, shown above the name while the page has no picture of its
  # own. On unless the owner turns it off.
  def show_logo?
    theme["show_logo"] != false
  end

  # The workspace's brand kit, read once per page object.
  def brand_kit
    @brand_kit ||= BrandKit.new(workspace).to_h
  end

  # The colours the page is drawn in. "Your brand" follows the kit while it has
  # been set up, and falls back to the default look before that.
  def theme_colors
    palette = brand_kit["palette"] if theme_preset == BioPages::Themes::BRAND && brand_kit["configured"]
    BioPages::Themes.colors(theme_preset, palette: palette)
  end

  # The kit's fonts and where each comes from, by slot ("heading", "body"),
  # only when the page is drawn in the brand.
  def theme_font_sources
    return {} unless theme_preset == BioPages::Themes::BRAND && brand_kit["configured"]

    brand_kit["font_sources"]
  end

  # The optional email sign-up form on the page.
  def signup_form
    @signup_form ||= BioPages::SignupForm.new(self)
  end

  def noindex?
    settings["noindex"] == true
  end

  def live?
    status_published? && disabled_at.nil? && !workspace.suspended?
  end

  # The host the page is served from: the workspace's own domain while its plan
  # still allows one, else Olli's page domain.
  def host
    domain = short_link_domain
    return domain.hostname if domain&.status_active? && ShortLinks::DomainAccess.allowed?(workspace)

    BioPages::Config.domain
  end

  def custom_domain?
    host.present? && host != BioPages::Config.domain
  end

  # What people put in their bios. The root of a custom domain, or /<handle>.
  def url
    return unless host

    custom_domain? ? "https://#{host}/" : "https://#{host}/#{handle}"
  end

  # Every short link behind this page's items, on every host it has used.
  def short_links_for_items
    ShortLink.where(bio_item_id: items.select(:id))
  end

  def disable!(reason)
    update!(status: "disabled", disabled_at: Time.current, disabled_reason: reason.to_s.first(200))
  end

  def enable!
    update!(status: "published", disabled_at: nil, disabled_reason: nil)
  end

  private

  def normalize_handle
    self.handle = BioPages::Handles.normalize(handle) if handle.present?
  end

  def clean_text
    self.display_name = display_name.to_s.squish.first(MAX_NAME)
    self.bio = bio.to_s.gsub(/\r\n?/, "\n").strip.first(MAX_BIO)
  end

  # The old handle keeps redirecting, and nobody else may take it, for 30 days.
  def remember_old_handle
    self.previous_handle = handle_was
    self.handle_changed_at = Time.current
  end

  def handle_is_allowed
    return if BioPages::Handles.problem(handle, page: self).nil?

    errors.add(:handle, BioPages::Handles.problem(handle, page: self))
  end

  def theme_is_known
    return if theme.blank?
    return errors.add(:theme, "is not recognised") unless theme.is_a?(Hash)

    preset = theme["preset"]
    errors.add(:theme, "has an unknown preset") if preset.present? && !BioPages::Themes.preset?(preset)
    errors.add(:theme, "has an unknown button shape") if theme["shape"].present? && SHAPES.exclude?(theme["shape"])
    errors.add(:theme, "has an unknown button style") if unknown?(theme["button_style"], BioPages::Themes::BUTTON_STYLES)
    errors.add(:theme, "has an unknown icon style") if unknown?(theme["icon_style"], BioPages::Icons::STYLES)
    errors.add(:theme, "has an unknown logo setting") if theme.key?("show_logo") && [true, false].exclude?(theme["show_logo"])
  end

  def unknown?(value, allowed)
    value.present? && allowed.exclude?(value)
  end

  def domain_belongs_to_workspace
    return if short_link_domain_id.blank?

    errors.add(:short_link_domain, "is not this workspace's") unless short_link_domain&.workspace_id == workspace_id
    errors.add(:short_link_domain, "was not set up for Link in bio") unless short_link_domain&.purpose_bio_page?
  end
end

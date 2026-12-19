# frozen_string_literal: true

# A straight line of five steps (spec 7.1, 11.4): when an RSS item or a signed
# webhook arrives, make a Studio image, write a post from a campaign prompt,
# attach the image, and schedule the post or hold it for an admin.
class Automation < ApplicationRecord
  include WorkspaceScoped

  TRIGGER_TYPES = %w[rss_item webhook].freeze
  PROMPT_MODES = %w[rotate first].freeze
  SCHEDULE_MODES = %w[next_open_slot next_weekday_9am immediately].freeze
  # Who writes the post: the campaign's prompts, or the platform writer agent.
  WRITERS = %w[campaign agents].freeze
  FIELDS = %w[title url summary image_url].freeze
  # Three failed runs in a row turn an automation off (spec 7.4).
  FAILURE_LIMIT = 3
  NO_STUDIO_PLAN = "This workspace's plan does not include Studio, which makes the image."
  NETWORK_NAMES = {
    "linkedin" => "LinkedIn", "twitter" => "X", "facebook" => "Facebook", "instagram" => "Instagram",
    "threads" => "Threads", "bluesky" => "Bluesky", "youtube" => "YouTube"
  }.freeze

  attr_encrypted :webhook_secret, key: Integration::ENCRYPTION_KEY, algorithm: "aes-256-gcm"

  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :rss_feed, optional: true
  belongs_to :studio_template, optional: true
  belongs_to :campaign, optional: true
  has_many :runs, class_name: "AutomationRun", dependent: :delete_all

  validates :name, presence: true, length: { maximum: 80 }
  validates :trigger_type, inclusion: { in: TRIGGER_TYPES }
  validates :prompt_mode, inclusion: { in: PROMPT_MODES }
  validates :schedule_mode, inclusion: { in: SCHEDULE_MODES }
  validates :writer, inclusion: { in: WRITERS }
  validate :parts_in_workspace

  before_validation :tidy
  before_create :issue_webhook_token, if: :webhook?

  scope :enabled, -> { where(enabled: true) }
  scope :ordered, -> { order(:created_at) }

  def webhook? = trigger_type == "webhook"
  def rss? = trigger_type == "rss_item"
  def agents_write? = writer == "agents"

  # A post agents wrote always waits for an admin: agents never publish.
  def holds_for_approval? = hold_for_approval || agents_write?

  # The network agents write for: of the chosen accounts' networks, the first
  # in Platforms' order (LinkedIn, then X, ...), so adding a network never
  # changes the one an existing automation writes for.
  def agent_platform
    platforms = social_accounts.map(&:platform)
    Platforms.supported.find { |platform| platforms.include?(platform) }
  end

  # A new signing secret, returned once and kept encrypted.
  def rotate_secret!
    secret = "whsec_#{SecureRandom.hex(32)}"
    update!(webhook_secret: secret)
    secret
  end

  # The body field that holds title, url, summary or image_url.
  def field_for(name) = field_map.fetch(name.to_s, name.to_s)

  # The accounts it posts to, in this workspace and still connected.
  def social_accounts
    workspace.social_accounts.status_active.where(id: social_account_ids)
  end

  # The campaign's prompts, in their order.
  def prompts
    return ComposePrompt.none unless campaign

    ComposePrompt.where(campaign_id: campaign_id).by_position
  end

  # What stops it being turned on, in the words the form shows.
  def readiness_problems
    problems = []
    problems << "Choose an RSS feed." if rss? && rss_feed.nil?
    problems << "Create a signing secret." if webhook? && webhook_secret.blank?
    problems << NO_STUDIO_PLAN unless studio_in_plan?
    problems << "Choose a Studio template." if studio_template.nil?
    problems << "That Studio template is not ready yet." if studio_template && !studio_template.ready?
    problems << "Choose a campaign." if campaign.nil?
    problems << "Choose at least one connected account." if social_accounts.none?
    problems.concat(agent_problems) if agents_write?
    problems
  end

  # Step 2 makes a Studio image, so the workspace's plan must include Studio.
  def studio_in_plan?
    PlanFeatureService.new(workspace).feature_enabled?(:studio)
  end

  # The sentence the list and the form show (spec 7.1).
  def summary
    [
      "When #{trigger_phrase}, make an image from the #{studio_template&.name || "chosen"} template",
      "#{agents_write? ? "have agents write" : "write"} a post from #{campaign&.title || "the chosen campaign"}" \
      "#{prompt_phrase unless agents_write?}",
      "attach the image, and #{schedule_phrase}."
    ].join(", ")
  end

  def networks_phrase
    names = social_accounts.map { |account| NETWORK_NAMES.fetch(account.platform, account.platform.to_s.capitalize) }.uniq
    names.empty? ? "the chosen accounts" : names.to_sentence(two_words_connector: " and ", last_word_connector: " and ")
  end

  private

  def trigger_phrase
    return "a webhook arrives" if webhook?

    "a new item appears in #{rss_feed&.name.presence || rss_feed&.url || "the chosen feed"}"
  end

  def prompt_phrase
    count = prompts.count
    return "" if count.zero?
    return " using its prompt" if count == 1

    prompt_mode == "rotate" ? " using each of its #{count} prompts in turn" : " using its first prompt only"
  end

  def schedule_phrase
    return "hold it for approval before it goes to #{networks_phrase}" if holds_for_approval?

    case schedule_mode
    when "immediately" then "post it on #{networks_phrase} straight away"
    when "next_weekday_9am" then "schedule it on #{networks_phrase} at 9:00 AM the next weekday"
    else "schedule it on #{networks_phrase} at the next open slot on the calendar"
    end
  end

  def agent_problems
    problem = ::Agents::Control.reason(::Agents::PlatformWriter.agent_name, workspace)
    return [problem] if problem
    return [] if agent_platform || social_accounts.none?

    ["Agents write for #{Platforms.names} only. Choose one of those accounts."]
  end

  def tidy
    self.name = name.to_s.strip
    self.social_account_ids = Array(social_account_ids).compact_blank.map(&:to_s).uniq
    map = field_map.is_a?(Hash) ? field_map.stringify_keys.slice(*FIELDS) : {}
    self.field_map = map.transform_values { |value| value.to_s.strip.slice(0, 64) }.compact_blank
  end

  def issue_webhook_token
    self.webhook_token ||= SecureRandom.urlsafe_base64(32)
    self.webhook_secret ||= "whsec_#{SecureRandom.hex(32)}"
  end

  def parts_in_workspace
    errors.add(:rss_feed, "belongs to another workspace") if rss_feed && rss_feed.workspace_id != workspace_id
    errors.add(:studio_template, "belongs to another workspace") if studio_template && studio_template.workspace_id != workspace_id
    errors.add(:campaign, "belongs to another workspace") if campaign && campaign.workspace_id != workspace_id
    return if social_account_ids.empty? || workspace.nil?

    found = workspace.social_accounts.where(id: social_account_ids).count
    errors.add(:social_account_ids, "include an account from another workspace") if found != social_account_ids.size
  end
end

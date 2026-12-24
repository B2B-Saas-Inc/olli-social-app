# frozen_string_literal: true

# Someone comments a keyword on the account's post and gets a private message
# with a link. Meta lets an app check three things about one person: their
# comment, their reply to the message and, on Instagram, whether they follow.
# Likes, shares and sends cannot be looked up, so those are only asked for.
# Meta's spam policy forbids holding content back for a like, share or follow,
# so no answer to an ask ever stops the link from being sent.
class CommentCampaign < ApplicationRecord
  include WorkspaceScoped

  PLATFORMS = %w[facebook instagram].freeze
  MATCH_MODES = %w[contains exact].freeze
  ASKS = { "like" => "like the post", "follow" => "follow us", "share" => "share the post",
           "send" => "send it to a friend" }.freeze
  SCOPES = {
    "facebook" => %w[pages_messaging pages_manage_metadata pages_read_engagement pages_read_user_content],
    "instagram" => %w[instagram_basic instagram_manage_comments instagram_manage_messages]
  }.freeze
  # Instagram refuses a longer message.
  MESSAGE_BYTES = 1000

  belongs_to :social_account, optional: true
  belongs_to :created_by, class_name: "User", optional: true
  has_many :contacts, class_name: "CommentCampaignContact", dependent: :delete_all

  before_validation :tidy

  validates :name, presence: true, length: { maximum: 80 }
  validates :match_mode, inclusion: { in: MATCH_MODES }
  validates :keywords, length: { maximum: 20 }
  validates :public_reply, length: { maximum: 500 }
  validates :link_url, length: { maximum: 500 }
  validate :account_can_be_used, :link_opens, :keywords_fit, :messages_fit, :public_reply_spins

  scope :enabled, -> { where(enabled: true) }

  def platform = social_account&.platform

  # Instagram answers whether a person follows, once they have replied.
  def checks_follow? = platform == "instagram" && asks.include?("follow")
  def waits_for_reply? = wait_for_reply || checks_follow?

  def first_message
    waits_for_reply? ? join(opening_message, ask_sentence) : join(delivery_message, ask_sentence)
  end

  def delivery_message = join(message, link_url)

  def ask_sentence
    wanted = ASKS.slice(*asks).except(*("follow" if checks_follow?)).values
    "If you can, please #{wanted.to_sentence}." if wanted.any?
  end

  def matches?(text)
    said = normalize(text)
    keywords.any? do |keyword|
      word = Regexp.escape(normalize(keyword))
      if match_mode == "exact"
        said.match?(/\A[^[:alnum:]]*#{word}[^[:alnum:]]*\z/)
      else
        said.match?(/(?<![[:alnum:]])#{word}(?![[:alnum:]])/)
      end
    end
  end

  def covers_post?(ids) = post_external_id.blank? || ids.include?(post_external_id)

  # What stops it being turned on, in the words the form shows.
  def problems
    found = account_problems
    found << "Add at least one keyword." if keywords.empty?
    found << "Write the message that delivers the link." if message.blank?
    found << "Write the first message, which asks for a reply." if waits_for_reply? && opening_message.blank?
    found << "Write the message that asks for a follow." if checks_follow? && follow_message.blank?
    found
  end

  # Checked again before every send, because access can change while it is on.
  def live?
    enabled? && !workspace.suspended? && workspace.workspace_subscription&.permits_use? != false &&
      FeatureFlagService.flags_for(workspace: workspace, user: nil)["comment_campaigns"] == true && problems.empty?
  end

  private

  def account_problems
    return ["Choose a Facebook Page or Instagram account."] unless social_account
    return ["Reconnect #{social_account.name} in Settings, Integrations."] unless social_account.connected?

    needed = SCOPES.fetch(platform)
    needed += ["pages_manage_engagement"] if platform == "facebook" && public_reply.present?
    found = []
    # The operator's word that Meta approved the app to message for this account.
    approved = CompanyMailbox.approved?(social_account, "write")
    granted = (needed - social_account.integration.scopes.to_a).empty?
    found << "Olli is not yet approved by Meta to send messages for #{social_account.name}." unless approved
    found << "Reconnect #{social_account.name} and allow access to comments and messages." unless granted
    found
  end

  def normalize(text) = text.to_s.unicode_normalize(:nfkc).downcase.strip
  def join(*parts) = parts.compact_blank.join("\n\n")

  def tidy
    self.name = name.to_s.strip
    self.keywords = Array(keywords).map { |word| word.to_s.strip }.compact_blank.uniq(&:downcase)
    self.asks = ASKS.keys & Array(asks)
    %i[opening_message follow_message message public_reply link_url post_external_id post_title post_url].each do |field|
      self[field] = self[field].to_s.strip.presence
    end
    self.post_title = post_title&.truncate(120)
    self.post_title = self.post_url = nil unless post_external_id
  end

  def account_can_be_used
    return unless social_account

    errors.add(:social_account, "belongs to another workspace") if social_account.workspace_id != workspace_id
    errors.add(:social_account, "must be a Facebook Page or Instagram account") if PLATFORMS.exclude?(platform)
  end

  def link_opens
    return if link_url.blank? || link_url.match?(%r{\Ahttps?://[^\s/]+\S*\z})

    errors.add(:base, "The link must start with http:// or https://.")
  end

  def keywords_fit
    return if keywords.all? { |word| word.length <= 50 && normalize(word).match?(/[[:alnum:]]/) }

    errors.add(:keywords, "must each contain a letter or number and be 50 characters or fewer")
  end

  def public_reply_spins
    return if CommentCampaigns::Spintax.valid?(public_reply)

    errors.add(:public_reply, "has a { or } without its pair")
  end

  def messages_fit
    return if [first_message, follow_message, delivery_message].all? { |text| text.to_s.bytesize <= MESSAGE_BYTES }

    errors.add(:base, "Each message must be 1,000 characters or fewer, including the link and what you ask for.")
  end
end

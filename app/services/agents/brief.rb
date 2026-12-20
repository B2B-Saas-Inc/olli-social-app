# frozen_string_literal: true

module Agents
  # What a person asks the orchestrator for, checked in code before any model
  # sees it.
  #
  #   Brief.from(workspace:, user:, params: { goal: "Our Lisbon office opens", platforms: ["linkedin"],
  #                                          sources: ["https://..."], author_ids: [...], campaign_id: nil })
  #
  # - goal: what the posts are about (required).
  # - platforms: networks with a writer (Platforms.supported).
  # - sources: links or pasted text the posts may draw on; at most five.
  # - author_ids: active members to write as; the person asking by default.
  # - campaign_id: a campaign in this workspace, which the drafts join.
  # - angle: an angle every post takes, instead of one per post.
  # - image: { mode: "freeform" } for a graphic Olli designs for the post in
  #   Studio, or { mode: "template", template_id: } to fill a Studio template;
  #   left out (or mode "none") for text only. See Agents::PostImages.
  class Brief
    class Invalid < StandardError; end

    IMAGE_MODES = %w[none freeform template].freeze

    MAX_SOURCES = 5
    MAX_AUTHORS = 3
    MAX_GOAL = 2000
    MAX_SOURCE_TEXT = 6000

    attr_reader :goal, :platforms, :sources, :authors, :campaign, :angle, :image

    def self.from(workspace:, user:, params:)
      new(workspace: workspace, user: user, params: params.to_h.deep_stringify_keys)
    end

    def initialize(workspace:, user:, params:)
      @workspace = workspace
      @goal = params["goal"].to_s.strip
      @platforms = Array(params["platforms"]).map(&:to_s).uniq
      @sources = Array(params["sources"]).map { |source| normalize_source(source) }.compact
      @authors = find_authors(Array(params["author_ids"]).presence || [user&.id])
      @campaign = params["campaign_id"].presence && workspace.campaigns.find_by(id: params["campaign_id"])
      @angle = params["angle"].to_s.strip.presence
      @image = read_image(params["image"])
      check!(params)
    end

    # Every author and platform pair the brief asks for.
    def pairs
      authors.product(platforms)
    end

    def to_h
      { "goal" => goal, "platforms" => platforms, "sources" => sources, "author_ids" => authors.map(&:id),
        "campaign_id" => campaign&.id, "angle" => angle, "image" => image }.compact
    end

    # The ready Studio template the image is made from, when the brief names one.
    def image_template
      return nil unless image&.dig("mode") == "template"
      return @image_template if defined?(@image_template)

      @image_template = @workspace.studio_templates.listed.find_by(id: image["template_id"], status: "ready")
    end

    private

    def check!(params)
      problems = []
      problems << "Say what the posts are about." if goal.empty?
      problems << "Keep the brief under #{MAX_GOAL} characters." if goal.length > MAX_GOAL
      problems << "Choose at least one network." if platforms.empty?
      unknown = platforms - Platforms.supported
      problems << "Agents can't write for #{unknown.to_sentence} yet." if unknown.any?
      problems << "Give at most #{MAX_SOURCES} sources." if sources.size > MAX_SOURCES
      problems << "Choose at most #{MAX_AUTHORS} people to write as." if authors.size > MAX_AUTHORS
      problems << "Only members of this workspace can be authors." if authors.size < author_count(params)
      problems << "That campaign isn't in this workspace." if params["campaign_id"].present? && campaign.nil?
      problems << image_problem(params["image"])
      raise Invalid, problems.compact.join(" ") if problems.compact.any?
    end

    # nil for no image; otherwise { "mode" => ..., "template_id" => ... }.
    def read_image(raw)
      raw = raw.is_a?(Hash) ? raw.stringify_keys : {}
      mode = raw["mode"].to_s
      return nil unless %w[freeform template].include?(mode)

      { "mode" => mode, "template_id" => (raw["template_id"].to_s.presence if mode == "template") }.compact
    end

    def image_problem(raw)
      mode = raw.is_a?(Hash) ? raw.stringify_keys["mode"].to_s : ""
      return "An image is made freeform or from a template." unless mode.empty? || IMAGE_MODES.include?(mode)

      "Choose a ready Studio template for the image." if mode == "template" && image_template.nil?
    end

    def author_count(params)
      (Array(params["author_ids"]).presence || [nil]).uniq.size
    end

    def find_authors(ids)
      members = WorkspaceMembership.active_members.where(workspace_id: @workspace.id).select(:user_id)
      User.where(id: members).where(id: ids.compact.uniq).to_a
    end

    # A link, or pasted text, as { "url" => ..., "text" => ... }.
    def normalize_source(source)
      source = source.is_a?(Hash) ? source.stringify_keys : { "text" => source.to_s }
      text = source["text"].to_s.strip
      url = source["url"].to_s.strip.presence || text[%r{\Ahttps?://\S+\z}]
      return nil if url.blank? && text.blank?

      url ? { "url" => url } : { "text" => text.first(MAX_SOURCE_TEXT) }
    end
  end
end

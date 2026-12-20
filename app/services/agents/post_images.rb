# frozen_string_literal: true

module Agents
  # Makes the image a brief asks for and attaches it to the drafts a run saved:
  # one image for each author, on every network's draft of theirs, so the posts
  # open in Compose as one post with one picture. Studio draws the standard
  # shapes, and each network gets the one that fits it.
  #
  # - "freeform": Olli designs a graphic for the post (Ai::StudioDesignService).
  #   The design is kept as a Studio template of origin "agent", out of the
  #   template list, so a person can still open and change it.
  # - "template": the Studio template the brief names is filled with copy for
  #   the post (Ai::StudioTemplateService#suggest_copy); its pictures stay.
  #
  # Either way it is one AI request against the plan's monthly allowance for
  # each author, logged like Studio's own. The drafts still wait for a person:
  # nothing here schedules or publishes. A failure leaves the drafts as text
  # and says why in the run's output; it never fails the run.
  class PostImages
    FAILURES = [
      ::Ai::BaseService::QuotaExceededError, ::Ai::BaseService::ProviderError, ::Ai::BaseService::RateLimitError,
      ::Studio::TemplateSchema::Invalid, ::Studio::RenderSaver::Refused, ActiveRecord::RecordInvalid,
      ActiveRecord::RecordNotFound, Faraday::Error
    ].freeze
    UNAVAILABLE = "Olli could not make the image just now."

    # What leaves the drafts as text. libvips is loaded on first use, not at
    # boot (Gemfile), so its error is named only once it exists.
    def self.failures
      defined?(::Vips::Error) ? FAILURES + [::Vips::Error] : FAILURES
    end

    # Why this workspace cannot have images made, as a tool or endpoint
    # answers it, or nil. Studio's own plan and module checks.
    def self.refusal(workspace, user)
      ::Ai::FeatureGate.new(workspace: workspace, user: user).refusal(module_flag: :studio, plan_feature: :studio)
    end

    def initialize(workspace:, user:, brief:, run: nil)
      @workspace = workspace
      @user = user
      @brief = brief
      @run = run
    end

    # +rows+ are the orchestrator's saved drafts ({ "draft_id", "author_id",
    # ... }); each one given an image gains "asset_id". Returns the "image"
    # part of the run's output, or nil when the brief asks for no image.
    def call(rows)
      image = @brief.image
      return nil unless image

      refusal = self.class.refusal(@workspace, @user)
      return image.merge("status" => "skipped", "error" => refusal[:error]) if refusal

      made = rows.group_by { |row| row["author_id"] }.count { |author_id, group| illustrate(author_id, group) }
      image.merge("status" => made.positive? ? "added" : "failed", "error" => @problem).compact
    end

    private

    def illustrate(author_id, rows)
      drafts = @workspace.drafts.where(id: rows.pluck("draft_id")).to_a
      author = User.find_by(id: author_id)
      return false if drafts.empty? || author.nil?

      asset, words = make(author, drafts.max_by { |draft| draft.content.to_s.length })
      item = { "asset_id" => asset.id, "alt_text" => words.presence }.compact
      drafts.each { |draft| draft.update!(media_items: [item]) }
      rows.each { |row| row["asset_id"] = asset.id }
      true
    rescue *self.class.failures => e
      @problem = e.is_a?(::Ai::BaseService::QuotaExceededError) || e.is_a?(::Studio::TemplateSchema::Invalid) ? e.message : UNAVAILABLE
      Rails.error.report(e, handled: true, context: { agent_run_id: @run&.id, feature: "agent_post_image" })
      false
    end

    # [the image's main asset, the words on it].
    def make(author, lead)
      template, values = @brief.image["mode"] == "template" ? filled_template(lead) : designed(author, lead)
      result = ::Studio::Draw.new(template: template, user: author).call(values: values)
      [result.asset, words_on(template, values)]
    end

    def filled_template(lead)
      template = @brief.image_template || raise(ActiveRecord::RecordNotFound, "The Studio template is gone.")
      topic = "#{@brief.goal}\n\nThe post it goes with:\n#{lead.content}".slice(0, 2000)
      [template, ::Ai::StudioTemplateService.new.suggest_copy(template: template, topic: topic, user: @user)]
    end

    def designed(author, lead)
      design = ::Ai::StudioDesignService.new.design(workspace: @workspace, user: @user, prompt: @brief.goal, post: lead.content)
      template = @workspace.studio_templates.create!(
        created_by: author, origin: "agent", status: "ready", name: "Post image · #{@brief.goal.squish.truncate(80)}".slice(0, 120),
        prompt: @brief.goal.slice(0, StudioTemplate::MAX_PROMPT), definition: design[:definition], ai_model: design[:model],
        source_ref: { "agent_run_id" => @run&.id }.compact
      )
      ::Studio::TemplateBuild.add_thumbnail(template)
      [template, {}]
    end

    # The text a person would read on the image, as its description.
    def words_on(template, values)
      texts = template.definition["layers"].to_a.filter_map do |layer|
        next unless layer["type"] == "text"

        filled = values[layer["field"]] if layer["field"]
        (filled.is_a?(String) ? filled : layer["text"]).to_s.squish.presence
      end
      texts.uniq.join(". ").truncate(::Social::MediaRules::MAX_ALT_TEXT)
    end
  end
end

# frozen_string_literal: true

module Agents
  # Reads how a workspace's posts performed and keeps what works as
  # insights in its context store, where the writers and the scheduler read
  # them. Code computes every number (PostMetrics::Performance); the model
  # only chooses what matters and says it plainly. Each insight cites the
  # findings it rests on and passes InsightCheck before it is saved. Insights
  # apply at once, expire after INSIGHT_DAYS, and a later run replaces one on
  # the same finding.
  #
  # Input: { "days" => 90 } — how far back to look (optional).
  class Analytics < Base
    self.agent_name = "analytics"
    self.prompt_name = "agent_analytics"
    self.max_iterations = 12
    self.max_cost_usd = BigDecimal("0.40")
    self.default_prompt = <<~PROMPT
      You study how a team's social posts performed and keep short notes on what works. Writers read
      these notes before they write, and the scheduler reads them before it picks a time, so a wrong
      note makes worse posts.

      1. Read the numbers with performance. Every number you use comes from there; never work one out
         yourself.
      2. Read the notes already kept with list_insights.
      3. Save at most five insights with save_insight. Each one:
         - rests on findings with a lift of at least 0.2 either way, and cites their ids;
         - says what the posts showed, with the network, the number of posts and the period, for
           example: "On LinkedIn, posts that end with a question got about 40% more engagement than
           usual (12 posts, last 90 days).";
         - then says what to do: "End with a plain question to the reader when it fits.";
         - describes what went together, never what caused what;
         - is about one author only when the finding is, and then passes that author_id.
         Prefer findings with more posts. Skip a finding whose group is "night" or that a single unusual
         post could explain (look at the best and weakest posts).
      4. Retire a kept insight with retire_insight when the new numbers no longer support it.

      If performance says no network has enough posts with numbers yet, save nothing and say so.
      End with up to three plain recommendations, one per line, then a one-line summary of what you
      changed.
    PROMPT

    INSIGHT_DAYS = 30
    DEFAULT_DAYS = 90

    # Whether there are enough posts with numbers for the agent to say anything.
    def self.enough_data?(workspace, days: DEFAULT_DAYS)
      PostMetrics::Performance.new(workspace, days: days).call["networks"].any? { |n| n["enough_for_findings"] }
    end

    def prompt
      "Find what has worked in this workspace's posts over the last #{days} days, and update the insights."
    end

    def tools
      [performance_tool, list_insights_tool, save_insight_tool, retire_insight_tool]
    end

    def parse_output(content)
      { "summary" => content.to_s.strip, "saved" => saved_ids }
    end

    private

    def days = (input["days"] || DEFAULT_DAYS).to_i

    def performance
      @performance ||= PostMetrics::Performance.new(workspace, days: days).call
    end

    def findings_by_id
      @findings_by_id ||= performance["findings"].index_by { |finding| finding["id"] }
    end

    def saved_ids
      @saved_ids ||= []
    end

    def performance_tool
      ::RubyPi::Tool.define(
        name: :performance,
        description: "Returns how the workspace's published posts performed: each network's usual post, " \
                     "findings that compare groups of posts with it, and its best and weakest posts.",
        parameters: ::RubyPi::Schema.object
      ) do |_args|
        next performance if performance["findings"].any?

        performance.merge("note" => "No network has #{PostMetrics::Performance::MIN_POSTS} posts with numbers " \
                                    "in this period, so there are no findings.")
      end
    end

    def list_insights_tool
      ::RubyPi::Tool.define(name: :list_insights, description: "Lists the insights currently kept.",
                            parameters: ::RubyPi::Schema.object) do |_args|
        insights.map do |entry|
          { id: entry.id, title: entry.title, body: entry.body, author_id: entry.author_id, source: entry.source_type,
            finding: entry.source_ref&.delete_prefix("analytics:"), expires_at: entry.expires_at&.iso8601 }
        end
      end
    end

    def save_insight_tool
      ::RubyPi::Tool.define(
        name: :save_insight, description: "Saves an insight for writers and the scheduler. It applies at once.",
        parameters: ::RubyPi::Schema.object(
          title: ::RubyPi::Schema.string("A short name, such as 'Questions at the end'", required: true),
          body: ::RubyPi::Schema.string("What the posts showed, then what to do. Under 600 characters",
                                        required: true),
          finding_ids: ::RubyPi::Schema.array(description: "The ids of the findings from performance this rests on",
                                              required: true, items: ::RubyPi::Schema.string, min_items: 1),
          author_id: ::RubyPi::Schema.string("Only when the insight is about one author's posts")
        )
      ) do |args|
        save_insight(args)
      end
    end

    def retire_insight_tool
      ::RubyPi::Tool.define(
        name: :retire_insight, description: "Retires an insight the numbers no longer support.",
        parameters: ::RubyPi::Schema.object(
          id: ::RubyPi::Schema.string("The insight's id", required: true),
          reason: ::RubyPi::Schema.string("Why it no longer holds", required: true)
        )
      ) do |args|
        entry = insights.find { |insight| insight.id == args[:id] }
        next { error: "No such insight." } unless entry
        next { error: "A person wrote this insight; leave it." } unless entry.source_type == "agent"

        ContextStore.retire(entry, by: run_record, reason: "#{agent_name}: #{args[:reason]}")
        { retired: entry.id }
      end
    end

    def insights
      workspace.context_entries.current.where(kind: "insight").order(created_at: :desc).to_a
    end

    def save_insight(args)
      ids = Array(args[:finding_ids]).map(&:to_s).uniq
      cited = ids.filter_map { |id| findings_by_id[id] }
      unknown = ids - cited.pluck("id")
      return { error: "These are not findings from performance: #{unknown.join(", ")}." } if unknown.any?

      author = author_for(args[:author_id], cited)
      return author if author.is_a?(Hash)

      problem = InsightCheck.new(insight: args[:body], findings: cited).problem
      return { error: problem } if problem

      entry = ContextStore.add(workspace: workspace, kind: "insight", title: args[:title], body: args[:body],
                               author: author, source_type: "agent", source_ref: "analytics:#{ids.min}",
                               expires_at: INSIGHT_DAYS.days.from_now, by: run_record)
      saved_ids << entry.id
      { saved: entry.id, status: entry.status, expires_at: entry.expires_at&.iso8601 }
    rescue ActiveRecord::RecordInvalid => e
      { error: e.record.errors.full_messages.to_sentence }
    end

    # The author an insight is about, or nil for the whole workspace. An
    # author's insight must cite that author's finding.
    def author_for(id, cited)
      return nil if id.blank?

      user = User.where(id: WorkspaceMembership.active_members.where(workspace_id: workspace.id).select(:user_id))
                 .find_by(id: id)
      return { error: "No such author in this workspace." } unless user
      return { error: "Cite this author's own finding." } unless cited.any? { |f| f["factor"] == "author" && f["group"] == user.id }

      user
    end
  end
end

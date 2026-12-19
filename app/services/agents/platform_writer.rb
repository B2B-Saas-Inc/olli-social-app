# frozen_string_literal: true

module Agents
  # Writes one post for one network as one author. One class serves every
  # network; Platforms::Spec and the spec's managed prompt hold what differs.
  #
  # The model reads the author's posts, writes four to six candidates and
  # submits them. Code checks each (CandidateChecks) and Jev gates and ranks
  # them (Judge); the model sees the results and may submit once more to
  # repair. The run's output is the best passing candidates, at most three,
  # with their scores. If the brief lacks something only a person knows, the
  # model asks for it instead of making it up.
  #
  # Input (from Agents::Orchestrator): platform, author_id, goal, angle,
  # sources ([{ "url", "text" }]), notes (a ContextStore::Pack), and optional
  # length ("short", "medium", "long"), cta ("none", "question", "link") and
  # direction (a sentence from the orchestrator).
  class PlatformWriter < Base
    self.agent_name = "platform_writer"
    self.max_iterations = 8
    self.max_cost_usd = BigDecimal("0.40")
    self.default_prompt = <<~PROMPT
      You write social posts for one person, in their voice, for one network. A colleague of theirs will
      read your draft before anything is posted.

      {{platform_guidance}}

      How to work:
      1. Call author_posts and read how this person actually writes: how they open, sentence length, words
         they use and avoid, how they end. Write the way they do, not the way posts usually sound.
      2. Write 4 to 6 different candidates and send them with submit_candidates. Make them differ in their
         opening and structure, not only in wording.
      3. submit_candidates tells you which failed and why, and how the rest ranked. If none passed, or the
         best are weak, fix what it names and submit once more. You get two submissions.
      4. Reply with one line on what you wrote.

      Rules:
      - Use only facts, numbers, names and quotes found in the goal, the sources or the notes. If the post
        needs a detail you don't have (a number, a customer's name, a date), call ask_for_detail instead of
        inventing it.
      - Follow every rule in the notes.
      - Plain text only. No hashtags unless the guidance allows them, no emojis unless the author uses them.
      - Never ask readers to comment, like or share for the sake of it.
    PROMPT

    MAX_SUBMISSIONS = 2
    NO_SOURCES = "None. Write from the author's own view and stay near the short end of the band. Don't add " \
                 "examples, numbers or names to fill the post out."
    KEEP = 3
    LENGTHS = { "short" => "near the short end", "medium" => "mid-range", "long" => "near the long end" }.freeze
    CTAS = { "none" => "No call to action.", "question" => "End with one real question the author wants answered.",
             "link" => "Point to the source link." }.freeze

    def spec = @spec ||= Platforms.spec(input["platform"])
    delegate :prompt_name, to: :spec

    def author
      return @author if defined?(@author)

      members = WorkspaceMembership.active_members.where(workspace_id: workspace.id).select(:user_id)
      @author = User.where(id: members).find_by(id: input["author_id"])
    end

    def prompt
      raise Error, "The author is not a member of this workspace." unless author

      <<~TEXT
        Write a #{spec.name} post as #{author.full_name}.

        Goal: #{input["goal"]}
        Angle: #{input["angle"].presence || "your choice"}
        Length: #{LENGTHS.fetch(input["length"].to_s, "whatever suits it")}, within the network's band.
        #{CTAS.fetch(input["cta"].to_s, CTAS["none"])}
        #{"Direction: #{input["direction"]}" if input["direction"].present?}

        Sources:
        #{sources_text}

        Notes (rules, voice and facts kept for this workspace):
        #{input["notes"].presence || "None."}
      TEXT
    end

    def prompt_variables
      { "platform_guidance" => spec.to_prompt }
    end

    def tools
      [author_posts_tool, submit_tool, ask_for_detail_tool]
    end

    def parse_output(content)
      best = (@kept || []).first(KEEP)
      @needs_detail ||= source_question if best.empty?
      raise Error, failure_message if best.empty? && @needs_detail.nil?

      {
        "platform" => spec.platform, "author_id" => author.id, "summary" => content.to_s.strip,
        "candidates" => best, "rejected" => @rejected.to_i, "submissions" => @submissions.to_i,
        "ranked_by" => @ranked_by, "needs_detail" => @needs_detail
      }.compact
    end

    private

    def sources
      Array(input["sources"])
    end

    def sources_text
      return NO_SOURCES if sources.empty?

      sources.map.with_index(1) do |source, i|
        "#{i}. #{source["url"]}\n#{source["text"].to_s.truncate(3000)}".strip
      end.join("\n\n")
    end

    def own_posts
      @own_posts ||= ContextSteward.posts_for(workspace, author, limit: 10).pluck("text")
    end

    def author_posts_tool
      ::RubyPi::Tool.define(
        name: :author_posts, description: "The author's own posts and writing samples, newest first.",
        parameters: ::RubyPi::Schema.object
      ) do |_args|
        { author: author.full_name, posts: own_posts.presence || "No posts yet: write plainly and specifically." }
      end
    end

    def submit_tool
      ::RubyPi::Tool.define(
        name: :submit_candidates,
        description: "Submits candidate posts for checking and ranking. You get #{MAX_SUBMISSIONS} submissions.",
        parameters: ::RubyPi::Schema.object(
          candidates: ::RubyPi::Schema.array(description: "4 to 6 candidate posts, plain text", required: true,
                                             items: ::RubyPi::Schema.string, min_items: 1, max_items: 6)
        )
      ) do |args|
        submit(Array(args[:candidates]).map(&:to_s).first(6))
      end
    end

    def ask_for_detail_tool
      ::RubyPi::Tool.define(
        name: :ask_for_detail,
        description: "Asks the person for a detail the post needs and that you must not invent. Ends your work.",
        parameters: ::RubyPi::Schema.object(
          question: ::RubyPi::Schema.string("One short question for the person", required: true)
        )
      ) do |args|
        @needs_detail = args[:question].to_s.strip.truncate(300)
        { result: "Noted. Stop now and reply with one line saying what you need." }
      end
    end

    def submit(candidates)
      @submissions = @submissions.to_i + 1
      return { error: "You have used your #{MAX_SUBMISSIONS} submissions. Reply now." } if @submissions > MAX_SUBMISSIONS
      return { error: "Send at least one candidate." } if candidates.empty?

      reviews = Review.new(writer: self, spec: spec, brief: judge_brief, own_posts: own_posts).call(candidates)
      keep(reviews)
      feedback(reviews)
    end

    def judge_brief
      { "goal" => input["goal"].to_s, "angle" => input["angle"].to_s, "direction" => input["direction"].to_s,
        "author" => author.full_name, "company" => workspace.name,
        "sources" => sources.map { |source| [source["url"], source["text"]].compact.join("\n") },
        "notes" => input["notes"].to_s }
    end

    # Why nothing passed, in the person's terms: the problem most candidates had.
    def failure_message
      common = common_problem
      ["No #{spec.name} draft passed its checks.", ("Most failed because: #{common}" if common)].compact.join(" ")
    end

    def common_problem = Array(@problems).tally.max_by { |_, count| count }&.first

    # A brief with nothing to stand on: every draft reached for a fact the
    # brief doesn't give. That is a question for the person, not a failure.
    def source_question
      return unless sources.empty? && common_problem == "It #{Judge::REASONS[:invented]}."

      "Each #{spec.name} draft needed a fact, number or example the brief doesn't give. " \
        "Add a source for the post to stand on: a link, a number or an example."
    end

    # The passing candidates of every submission, best first.
    def keep(reviews)
      @problems = Array(@problems) + reviews.flat_map { |review| Array(review["problems"]).map { |p| p.sub(/:.*\z/m, ".") } }
      @ranked_by = reviews.first&.dig("ranked_by")
      passing = reviews.select { |review| review["passed"] }
      @rejected = @rejected.to_i + (reviews.size - passing.size)
      all = (@kept || []) + passing.map { |review| review.except("index", "ranked_by") }
      @kept = all.each_with_index.sort_by { |review, i| [-(review["rank"] || 0), i] }.map(&:first)
    end

    def feedback(reviews)
      {
        results: reviews.map { |review| review.slice("index", "passed", "problems", "rank") },
        submissions_left: MAX_SUBMISSIONS - @submissions
      }
    end
  end
end

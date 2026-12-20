# frozen_string_literal: true

module Agents
  # Turns a Brief into drafts: one per author and network, each written by a
  # PlatformWriter child run. Plans the angle, length and call to action for
  # each post, hands each writer the workspace's notes for it
  # (ContextStore::Pack), and saves the best candidate as a draft that records
  # the writer run. Nothing is scheduled or published. Where the workspace lets
  # agents schedule (Autonomy), each draft waits in its author's Approvals, and
  # approving it schedules it (Agents::Approval); otherwise it is a plain draft.
  #
  # When the brief asks for an image, PostImages makes one in Studio for each
  # author once the writers are done and attaches it to that author's drafts.
  #
  # Input: a Brief#to_h. Output: the drafts saved, the details writers asked
  # for, the pairs left without a draft, and how the image went.
  class Orchestrator < Base
    self.agent_name = "orchestrator"
    self.prompt_name = "agent_orchestrator"
    self.max_iterations = 10
    self.max_cost_usd = BigDecimal("2.50")
    self.tool_timeout = 240
    # Queues a run for +brief+, which OrchestratorJob starts. Used by the
    # agent runs endpoint, by the avatar when it hands a request on, and by a
    # weekly plan (+parent+, the planner run) for each post it planned.
    def self.queue(workspace:, user:, brief:, trigger: "user", parent: nil, wait: nil)
      run = workspace.agent_runs.create!(
        user: user, agent: agent_name, trigger: trigger, status: "queued", parent_run: parent,
        input: brief.to_h, trace_id: SecureRandom.uuid, span_id: SecureRandom.uuid
      )
      (wait&.positive? ? OrchestratorJob.set(wait: wait) : OrchestratorJob).perform_later(run.id)
      run
    end

    self.default_prompt = <<~PROMPT
      You plan social posts for a team and hand each one to a writer. You never write posts yourself.

      For every author and network pair in the brief, call write_post once. Call them all in the same turn so
      the writers work in parallel. For each, choose:
      - angle: how this post comes at the goal. Give different pairs different angles, so the posts don't
        share one structure. Start from the suggested angle unless the brief or the notes suggest a better one.
      - length and cta: what suits the network and the goal.
      - direction: one sentence of guidance only if the writer needs it.

      If a writer asks for a detail, don't guess it and don't retry: report the question.
      If a write fails, you may retry that pair once with a different angle.
      Finish with one or two plain sentences for the person: what was drafted, and what is still needed and
      why. No markdown, lists, emojis or ids: the app shows each draft and question itself.
    PROMPT

    ANGLES = {
      "story" => "a specific moment or example, told briefly, and what it showed",
      "lesson" => "one thing learned, and why it matters to the reader",
      "opinion" => "a clear view the author holds, and the reason for it",
      "how_to" => "a practical step the reader can take",
      "behind_the_scenes" => "how the work actually happened",
      "news" => "what happened, plainly, and what it means for the reader"
    }.freeze
    # Writer runs per pair, retries included.
    RUNS_PER_PAIR = 2

    def brief
      @brief ||= Brief.from(workspace: workspace, user: user, params: input)
    end

    def prompt
      <<~TEXT
        Goal: #{brief.goal}
        #{"Every post takes this angle: #{brief.angle}" if brief.angle}

        Pairs to write (author_id, network, suggested angle):
        #{pair_lines}

        Sources:
        #{source_lines}

        Angles you can choose from:
        #{ANGLES.map { |name, meaning| "- #{name}: #{meaning}" }.join("\n")}
      TEXT
    end

    def tools
      [write_post_tool]
    end

    def parse_output(content)
      saved = drafts.values
      wanted = brief.pairs.map { |author, platform| [author.id, platform] }
      done = saved.map { |row| [row["author_id"], row["platform"]] } +
             questions.map { |row| [row["author_id"], row["platform"]] }
      missing = (wanted - done).map { |author_id, platform| { "author_id" => author_id, "platform" => platform } }
      record_coverage(wanted.size, saved.size, missing.size)
      image = PostImages.new(workspace: workspace, user: user, brief: brief, run: run_record).call(saved) unless trigger == "eval"
      { "summary" => content.to_s.strip, "drafts" => saved, "needs_detail" => questions, "missing" => missing,
        "image" => image }.compact
    end

    private

    def drafts = @drafts ||= Concurrent::Map.new
    def questions = @questions ||= Concurrent::Array.new
    def runs = @runs ||= Concurrent::Map.new

    def pair_lines
      offset = workspace.drafts.where.not(agent_run_id: nil).count
      brief.pairs.each_with_index.map do |(author, platform), i|
        "- #{author.id} (#{author.full_name}), #{Platforms.spec(platform).name} [#{platform}], " \
          "#{ANGLES.keys[(offset + i) % ANGLES.size]}"
      end.join("\n")
    end

    def source_lines
      return "None." if sources.empty?

      sources.map.with_index(1) { |source, i| "#{i}. #{source["url"] || source["text"].truncate(300)}" }.join("\n")
    end

    # The brief's sources, links read once here for every writer.
    def sources
      @sources ||= brief.sources.map do |source|
        next source unless source["url"]

        fetched = Ai::BriefLinkContext.new.call(source["url"]).first
        source.merge("text" => fetched&.dig(:text).to_s)
      end
    end

    def write_post_tool
      ::RubyPi::Tool.define(
        name: :write_post, description: "Hands one post to the writer for a network and returns the draft it saved.",
        parameters: ::RubyPi::Schema.object(
          author_id: ::RubyPi::Schema.string("The author, from the brief", required: true),
          platform: ::RubyPi::Schema.string("The network", enum: Platforms.supported, required: true),
          angle: ::RubyPi::Schema.string("The angle", required: true),
          length: ::RubyPi::Schema.string("Length", enum: PlatformWriter::LENGTHS.keys),
          cta: ::RubyPi::Schema.string("Call to action", enum: PlatformWriter::CTAS.keys),
          direction: ::RubyPi::Schema.string("One sentence of guidance for the writer")
        )
      ) do |args|
        write_post(args.to_h.stringify_keys)
      end
    end

    def write_post(args)
      author = brief.authors.find { |candidate| candidate.id == args["author_id"] }
      problem = plan_problem(author, args)
      record_plan_check(args, problem)
      return { error: problem } if problem

      writer = run_writer(author, args)
      return { error: writer.error.presence || "The writer failed." } unless writer.status == "succeeded"

      handle(writer, author, args["platform"])
    rescue Halted, BudgetExceeded => e
      { error: e.message }
    end

    # Code checks that the parameters match the brief.
    def plan_problem(author, args)
      key = [args["author_id"], args["platform"]]
      return "That author isn't in the brief." unless author
      return "That network isn't in the brief." unless brief.platforms.include?(args["platform"])
      return "That post is already drafted." if drafts.key?(key)
      return "That pair has had its #{RUNS_PER_PAIR} writer runs." if runs.compute(key) { |n| n.to_i + 1 } > RUNS_PER_PAIR

      nil
    end

    def run_writer(author, args)
      notes = ContextStore::Pack.new(workspace: workspace, author: author, brief: brief.goal,
                                     platform: args["platform"]).call.text
      writer_input = args.slice("platform", "author_id", "length", "cta", "direction")
                         .merge("goal" => brief.goal, "angle" => brief.angle || args["angle"],
                                "sources" => sources, "notes" => notes)
      PlatformWriter.run(workspace: workspace, user: user, input: writer_input, trigger: "agent", parent: self)
                    .tap { |child| @meter.charge_usd!(child.cost_usd.to_d) }
    end

    def handle(writer, author, platform)
      output = writer.output
      if output["needs_detail"].present?
        questions << { "author_id" => author.id, "platform" => platform, "question" => output["needs_detail"] }
        return { needs_detail: output["needs_detail"] }
      end

      draft = save_draft(writer, author, platform, output["candidates"].first)
      { draft_id: draft.id, preview: draft.content.truncate(160), rank: output["candidates"].first["rank"],
        alternatives: output["candidates"].size - 1 }
    end

    def save_draft(writer, author, platform, best)
      draft = workspace.drafts.create!(user: author, content: best["text"], platform: platform,
                                       campaign_id: brief.campaign&.id, agent_run: writer,
                                       approval_state: Autonomy.may_schedule?(workspace) ? "waiting" : "none")
      drafts[[author.id, platform]] = { "draft_id" => draft.id, "author_id" => author.id, "platform" => platform,
                                        "writer_run_id" => writer.id, "rank" => best["rank"] }
      draft
    end

    def record_plan_check(args, problem)
      Ai::Evals.record(suite: "orchestrator_plan", subject: "#{args["author_id"]}:#{args["platform"]}", trace: trace,
                       checks: [Ai::Evals::Check.code(:matches_brief, passed: problem.nil?, value: problem)])
    end

    def record_coverage(wanted, saved, missing)
      Ai::Evals.record(suite: "orchestrator_coverage", trace: trace, checks: [
                         Ai::Evals::Check.code(:every_pair_answered, passed: missing.zero?, value: missing),
                         Ai::Evals::Check.code(:drafted, passed: saved == wanted, value: saved)
                       ])
    end
  end
end

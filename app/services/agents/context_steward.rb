# frozen_string_literal: true

module Agents
  # Keeps the workspace's context store useful: writes each author's voice
  # card from their own posts, proposes facts it finds in them, and retires
  # entries that no longer hold. Its facts wait for a person's approval (see
  # ContextStore); a voice card applies at once.
  #
  # Input: { "author_ids" => [...] } — whose voice cards to bring up to date.
  class ContextSteward < Base
    self.agent_name = "context_steward"
    self.prompt_name = "agent_context_steward"
    self.max_iterations = 12
    self.max_cost_usd = BigDecimal("0.40")
    self.default_prompt = <<~PROMPT
      You keep a social media team's shared notes accurate. Other agents read these notes before they
      write posts for the team, so a wrong note makes wrong posts.

      For each author you are given:
      1. Read their posts with author_posts.
      2. Read the notes already kept about them with list_entries.
      3. Write their voice card with save_voice_card: how this person actually writes, drawn only from
         their posts. Cover how they open, sentence length and rhythm, words and phrases they use often,
         what they never do (emojis, hashtags, exclamation marks, jargon), how they end, and their usual
         topics. Quote short phrases they really use. Write plain notes, under 1,200 characters. Never
         praise the author and never describe a habit you cannot point to in a post.
      4. If the posts state a lasting fact about the company (what it sells, who it serves, a number it
         repeats), propose it with propose_entry, quoting the sentence it comes from as evidence. Skip
         anything that will be out of date in a month.

      If a note you were given is plainly out of date or wrong given the posts, retire it with
      retire_entry and say why. If an author has fewer than three posts, skip their voice card and say so.
      End with a one-line summary of what you changed.
    PROMPT

    MIN_POSTS = 3
    POST_LIMIT = 15
    POST_CHARS = 1500

    def prompt
      authors = Array(input["author_ids"]).filter_map { |id| author(id) }
      return "No authors were given. Reply that there is nothing to do." if authors.empty?

      list = authors.map { |user| "- #{user.full_name} (author_id: #{user.id})" }.join("\n")
      "Bring the voice cards up to date for these authors:\n#{list}"
    end

    def tools
      [list_entries_tool, author_posts_tool, save_voice_card_tool, propose_entry_tool, retire_entry_tool]
    end

    def parse_output(content)
      { "summary" => content.to_s.strip }
    end

    # An author's own writing, newest first: writing samples and published posts.
    def self.posts_for(workspace, user, limit: POST_LIMIT)
      samples = WritingSample.where(workspace: workspace, user: user).order(created_at: :desc).limit(limit)
      published = CalendarEvent.status_published.where(workspace: workspace, user: user)
                               .where.not(content: [nil, ""]).order(published_at: :desc).limit(limit)
      posts = samples.map { |sample| post_row("writing sample", sample.created_at, sample.content) } +
              published.map { |post| post_row("#{post.platform} post", post.published_at, post.content) }
      posts.sort_by { |post| post["at"] || Time.zone.at(0) }.reverse.first(limit)
    end

    def self.post_row(source, at, text)
      { "source" => source, "at" => at, "text" => text.to_s.truncate(POST_CHARS) }
    end

    private

    def author(id)
      User.where(id: WorkspaceMembership.active_members.where(workspace_id: workspace.id).select(:user_id)).find_by(id: id)
    end

    def list_entries_tool
      ::RubyPi::Tool.define(
        name: :list_entries, description: "Lists the notes currently kept about the workspace and an author.",
        parameters: ::RubyPi::Schema.object(
          author_id: ::RubyPi::Schema.string("The author whose notes to include, besides the workspace's"),
          kind: ::RubyPi::Schema.string("Only notes of this kind", enum: ContextEntry::KINDS)
        )
      ) do |args|
        scope = workspace.context_entries.current.for_author(author(args[:author_id]))
        scope = scope.where(kind: args[:kind]) if args[:kind].present?
        scope.order(:kind, created_at: :desc).limit(50).map do |entry|
          { id: entry.id, kind: entry.kind, title: entry.title, body: entry.body, status: entry.status,
            source: entry.source_type, author_id: entry.author_id }
        end
      end
    end

    def author_posts_tool
      ::RubyPi::Tool.define(
        name: :author_posts, description: "Returns an author's own writing, newest first.",
        parameters: ::RubyPi::Schema.object(author_id: ::RubyPi::Schema.string("The author", required: true))
      ) do |args|
        user = author(args[:author_id])
        next { error: "No such author in this workspace." } unless user

        { author: user.full_name, posts: self.class.posts_for(workspace, user) }
      end
    end

    def save_voice_card_tool
      ::RubyPi::Tool.define(
        name: :save_voice_card, description: "Saves an author's voice card, replacing their last one.",
        parameters: ::RubyPi::Schema.object(
          author_id: ::RubyPi::Schema.string("The author", required: true),
          body: ::RubyPi::Schema.string("The voice card, under 1,200 characters", required: true)
        )
      ) do |args|
        save_voice_card(author(args[:author_id]), args[:body].to_s)
      end
    end

    def propose_entry_tool
      ::RubyPi::Tool.define(
        name: :propose_entry, description: "Proposes a lasting fact, product, audience or rule for a person to approve.",
        parameters: ::RubyPi::Schema.object(
          kind: ::RubyPi::Schema.string("What sort of note", enum: %w[fact product audience rule], required: true),
          title: ::RubyPi::Schema.string("A short name for the note", required: true),
          body: ::RubyPi::Schema.string("The note itself", required: true),
          evidence: ::RubyPi::Schema.string("The sentence from a post that shows it", required: true)
        )
      ) do |args|
        propose(args)
      end
    end

    def retire_entry_tool
      ::RubyPi::Tool.define(
        name: :retire_entry, description: "Retires a note that is out of date or wrong. Settings notes cannot be retired.",
        parameters: ::RubyPi::Schema.object(
          id: ::RubyPi::Schema.string("The note's id", required: true),
          reason: ::RubyPi::Schema.string("Why it no longer holds", required: true)
        )
      ) do |args|
        entry = workspace.context_entries.current.find_by(id: args[:id])
        next { error: "No such note." } unless entry
        next { error: "This note comes from settings; a person changes it there." } if entry.from_setting?

        ContextStore.retire(entry, by: run_record, reason: "#{agent_name}: #{args[:reason]}")
        { retired: entry.id }
      end
    end

    def save_voice_card(user, body)
      return { error: "No such author in this workspace." } unless user
      return { error: "Keep the card under 1,200 characters." } if body.length > 1200
      return { error: "#{user.full_name} edited their voice card by hand; leave it." } if hand_edited_card?(user)

      posts = self.class.posts_for(workspace, user)
      return { error: "This author has fewer than #{MIN_POSTS} posts; skip them." } if posts.size < MIN_POSTS

      problem = VoiceCardCheck.new(card: body, posts: posts).problem
      return { error: problem } if problem

      entry = ContextStore.add(workspace: workspace, kind: "voice", title: "#{user.full_name}'s voice", body: body,
                               author: user, source_type: "agent", source_ref: "voice_card", by: run_record)
      { saved: entry.id }
    end

    def hand_edited_card?(user)
      workspace.context_entries.current.exists?(author: user, kind: "voice", source_ref: "voice_card", source_type: "user")
    end

    def propose(args)
      problem = EvidenceCheck.new(note: args[:body].to_s, evidence: args[:evidence].to_s).problem
      return { error: problem } if problem

      entry = ContextStore.add(workspace: workspace, kind: args[:kind], title: args[:title], body: args[:body],
                               source_type: "agent", source_ref: nil, by: run_record)
      { id: entry.id, status: entry.status }
    rescue ActiveRecord::RecordInvalid => e
      { error: e.record.errors.full_messages.to_sentence }
    end
  end
end

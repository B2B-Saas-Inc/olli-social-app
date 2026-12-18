# frozen_string_literal: true

module Agents
  module Events
    # Refreshes an author's voice card after they publish or add a writing
    # sample, so writers use their newest voice before the weekly upkeep. It
    # runs the context steward only when the author has enough posts for a
    # card, has at least +new_posts+ posts since their card (or has none), and
    # the steward hasn't run for them within +cooldown+.
    class VoiceCardRefresh
      # New posts since the card that make a publish worth a refresh.
      NEW_POSTS = 3

      def initialize(workspace, author, event:, new_posts:, cooldown:)
        @workspace = workspace
        @author = author
        @event = event
        @new_posts = new_posts
        @cooldown = cooldown
      end

      # The steward's run, or why it didn't run.
      def call
        problem = reason_to_skip
        return problem if problem

        ContextSteward.run(workspace: @workspace, user: nil, trigger: "event",
                           input: { "author_ids" => [@author.id], "event" => @event })
      end

      private

      def reason_to_skip
        return "agent off" unless Control.allowed?(ContextSteward.agent_name, @workspace)
        return "not a member" unless member?
        return "ran recently" if ran_recently?

        posts = ContextSteward.posts_for(@workspace, @author)
        return "too few posts" if posts.size < ContextSteward::MIN_POSTS
        return "card is current" if new_since_card(posts) < @new_posts

        nil
      end

      def member?
        @workspace.workspace_memberships.active_members.exists?(user_id: @author.id)
      end

      def ran_recently?
        @workspace.agent_runs.where(agent: ContextSteward.agent_name, created_at: @cooldown.ago..)
                  .where.not(status: "halted")
                  .exists?(["input -> 'author_ids' ? :id", { id: @author.id }])
      end

      def new_since_card(posts)
        card_at = @workspace.context_entries.current.where(kind: "voice", source_ref: "voice_card", author: @author)
                            .maximum(:created_at)
        return posts.size unless card_at

        posts.count { |post| post["at"] && post["at"] > card_at }
      end
    end
  end
end

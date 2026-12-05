# frozen_string_literal: true

module Ai
  # Posts the assistant has prepared in a conversation and not sent. They are
  # sent only after the person has been shown them and has replied with a
  # confirmation as their very next message. This is enforced here, so no
  # wording from the model, or from anything it read, can skip it.
  class PendingPublication
    KEY = "pending_publication"
    LIFETIME = 30.minutes

    # The whole reply, ignoring case and punctuation, must be one of these.
    CONFIRMATIONS = ["yes", "confirm", "publish", "publish it", "publish them",
                     "yes publish", "yes publish it", "yes publish them"].freeze

    # turn: the user's message that the assistant is answering now.
    def initialize(conversation:, turn:)
      @conversation = conversation
      @turn = turn
    end

    # Adds a post to the ones prepared in this turn. Older ones are dropped.
    def add(post)
      change do |pending|
        pending = nil unless pending && pending["turn_id"] == @turn.id
        pending ||= { "turn_id" => @turn.id, "prepared_at" => Time.current.iso8601, "posts" => [] }
        pending["posts"] = pending["posts"].reject { |other| other == post } + [post]
        pending
      end
    end

    def posts_prepared_now
      pending = read
      pending && pending["turn_id"] == @turn.id ? pending["posts"] : []
    end

    # Records that the reply carrying the preview reached the conversation.
    def shown!
      change do |pending|
        pending&.merge("shown" => true)
      end
    end

    # Hands the prepared posts over exactly once, or says why they cannot be sent.
    # Returns [posts, nil] or [nil, reason].
    def take
      posts = reason = nil
      change do |pending|
        reason = refusal(pending)
        # Still waiting to be shown: asked in the same turn that prepared it.
        next pending if pending && pending["turn_id"] == @turn.id

        posts = pending["posts"] unless reason
        nil
      end
      [posts, reason]
    end

    private

    def refusal(pending)
      return "There is nothing waiting to be published. Prepare the post first." unless pending

      return "The user has not seen this post yet. End your reply now and wait for them to confirm it." if pending["turn_id"] == @turn.id
      unless pending["shown"] && pending["turn_id"] == previous_turn_id
        return "That preview is no longer current. Prepare the post again so the user can check it."
      end
      return "That preview has expired. Prepare the post again so the user can check it." if Time.zone.parse(pending["prepared_at"]) < LIFETIME.ago
      return if confirmed?

      "The user's reply was not a confirmation, so nothing was published. " \
        "If they still want it sent, prepare the post again and ask them to reply \"publish\"."
    end

    def confirmed?
      CONFIRMATIONS.include?(@turn.content.to_s.downcase.gsub(/[^\p{L}\p{N}\s]/, " ").squish)
    end

    def previous_turn_id
      @conversation.ai_messages.where(role: "user").where.not(id: @turn.id)
                   .where(created_at: ..@turn.created_at).order(created_at: :desc).pick(:id)
    end

    def read
      AiConversation.find(@conversation.id).metadata.to_h[KEY]
    end

    # Tools can run on their own threads, so every change takes the row lock.
    def change
      AiConversation.transaction do
        record = AiConversation.lock.find(@conversation.id)
        # A copy, so an edit made by the block still differs from what is stored.
        metadata = record.metadata.to_h.deep_dup
        pending = yield(metadata[KEY])
        updated = pending ? metadata.merge(KEY => pending) : metadata.except(KEY)
        record.update!(metadata: updated) unless updated == record.metadata
      end
    end
  end
end

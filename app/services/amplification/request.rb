# frozen_string_literal: true

module Amplification
  # Records what a member asked to do on an amplified post and sends it. Each
  # action happens at most once per member, network and kind; one that failed
  # may be asked for again, one that might have gone through may not.
  class Request
    class Refused < StandardError; end

    def initialize(user, post, source: "web")
      @user = user
      @post = post
      @source = source
      @options = Options.new(user, post)
    end

    # Queues the action and returns it. Raises Refused with a message the
    # member can read.
    def act(platform:, kind:, body: nil)
      target = @post.target_for(platform.to_s) || raise(Refused, "This post was not shared on that network.")
      reason = @options.refusal(target, kind.to_s)
      raise Refused, reason if reason

      body = body.to_s.strip.presence
      raise Refused, "Write a comment first." if kind.to_s == "comment" && body.nil?

      action = claim(target, kind.to_s, body)
      DeliverAmplificationActionJob.perform_later(action.id)
      action
    end

    # The member says they shared the post themselves, on a network Olli cannot
    # act on for them or by hand anyway. Labelled as self-reported everywhere.
    def self_report(platform:)
      target = @post.target_for(platform.to_s) || raise(Refused, "This post was not shared on that network.")
      action = AmplificationAction.find_or_create_by!(amplification_post: @post, user: @user, platform: target["platform"], kind: "share") do |row|
        row.workspace = @post.workspace
        row.status = "self_reported"
        row.source = @source
        row.target_post_id = target["id"]
      end
      join
      Points::Ledger.new.amplification(action)
      action
    rescue ActiveRecord::RecordNotUnique
      retry
    end

    private

    def claim(target, kind, body)
      account = @options.account_for(target["platform"])
      AmplificationAction.transaction do
        action = AmplificationAction.lock.find_or_initialize_by(amplification_post: @post, user: @user,
                                                                platform: target["platform"], kind: kind)
        if action.persisted? && AmplificationAction::STANDING.include?(action.status)
          raise Refused, "You already did that." if action.verified?
          raise Refused, "Check #{Options::NETWORK_NAMES[target["platform"]]}: this may already have gone through." if action.status == "unconfirmed"

          return action
        end

        action.update!(workspace: @post.workspace, social_account: account, target_post_id: target["id"], body: body,
                       status: "pending", source: @source, error_message: nil, proof_id: nil, verified_at: nil)
        join
        action
      end
    rescue ActiveRecord::RecordNotUnique
      retry
    end

    def join
      @post.amplification_participants.find_or_create_by!(user: @user)
    rescue ActiveRecord::RecordNotUnique
      nil
    end
  end
end

# frozen_string_literal: true

# Sends one member's like, comment or repost of an amplified post through their
# own account, then keeps the network's id as proof and credits their points.
# Never retried: a repost whose answer was lost must not be sent twice.
class DeliverAmplificationActionJob < ApplicationJob
  queue_as :integrations

  # Refusals the network meant: the member can try again later.
  REFUSED = [Faraday::ClientError, Social::PublishError, Linkedin::ReconnectRequiredError, Twitter::ReconnectRequiredError,
             Social::XAccess::PlanRequiredError, CircuitBreaker::CircuitOpenError, KeyError].freeze

  def perform(id)
    # Atomic fence before the network write. A timeout or dead worker must never replay it.
    return unless AmplificationAction.where(id: id, status: "pending").update_all(status: "sending", updated_at: Time.current) == 1

    action = AmplificationAction.includes(:amplification_post, :user, social_account: :integration).find(id)
    reason = refusal(action)
    return fail!(action, reason) if reason

    target = resolve(action)
    proof = Social::EngagementDelivery.new(actor: action.social_account, post: target, kind: action.kind,
                                           body: action.kind == "comment" ? action.body : nil).call
    action.update!(status: "verified", proof_id: proof.to_s.truncate(255), target_post_id: target, verified_at: Time.current)
    credit(action)
    announce(action)
  rescue *REFUSED => e
    fail!(action, message_for(e)) if action
  rescue StandardError => e
    raise unless action

    Rails.logger.warn("[DeliverAmplificationActionJob] #{id}: #{e.class}")
    action.update!(status: "unconfirmed", error_message: "We could not confirm this. Check the network before trying again.")
    announce(action)
  end

  private

  # Checked again here: the account, membership or module may have changed
  # since the member clicked.
  def refusal(action)
    post = action.amplification_post
    workspace = post.workspace
    return "Amplification is not available to you in this workspace." unless SlackAmplification.amplify_allowed?(workspace, action.user)

    account = action.social_account
    return "Your #{action.platform} account is no longer connected." unless account&.connected? && account.user_id == action.user_id &&
                                                                            account.account_type == "personal"

    target = post.target_for(action.platform)
    target && Amplification::Options.new(action.user, post).refusal(target, action.kind)
  end

  def resolve(action)
    target = action.target_post_id
    return target unless action.platform == "bluesky" && !Bluesky::Posts::AT_URI.match?(target.to_s)

    Bluesky::Posts.uri_for(target) || raise(Social::PublishError, "Bluesky could not find this post")
  end

  def fail!(action, reason)
    action.update!(status: "failed", error_message: reason.to_s.truncate(255))
    announce(action)
  end

  def message_for(error)
    case error
    when Faraday::TooManyRequestsError then "The network is limiting requests. Try again later."
    when Faraday::ConflictError then "The network says this was already done."
    when Linkedin::ReconnectRequiredError, Twitter::ReconnectRequiredError then "Reconnect this account in Settings."
    when Social::XAccess::PlanRequiredError then "Your workspace's plan does not include X."
    when CircuitBreaker::CircuitOpenError then "That network is not answering right now. Nothing was sent; try again later."
    else Social::ErrorMessage.from(error)
    end
  end

  def credit(action)
    Points::Ledger.new.amplification(action)
  rescue ActiveRecord::ActiveRecordError => e
    # Points::Reconcile credits it later.
    Rails.error.report(e, handled: true, context: { amplification_action_id: action.id })
  end

  def announce(action)
    BroadcastService.announce_activity(workspace_id: action.workspace_id, event_type: "amplification_updated", id: action.amplification_post_id)
  rescue StandardError => e
    Rails.logger.warn("[DeliverAmplificationActionJob] announce failed: #{e.class}")
  end
end

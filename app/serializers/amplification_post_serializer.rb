# frozen_string_literal: true

class AmplificationPostSerializer
  include JSONAPI::Serializer

  attributes :original_post_id, :platform, :content_preview, :target_audience,
             :post_url, :metrics, :created_at, :updated_at

  # Only what the page shows; ids and account ids stay on the server.
  attribute :live_links do |object|
    Array(object.live_links).map { |link| link.to_h.stringify_keys.slice("platform", "name", "url") }
  end

  attribute :participant_count do |object|
    object.participant_count
  end

  attribute :submitted_by do |object|
    user = object.submitted_by
    next unless user

    {
      id: user.id,
      display_name: user.display_name || user.full_name,
      photo_url: user.photo_url
    }
  end

  # How each participant took part: "verified" once a network confirmed one of
  # their actions, otherwise "self_reported" or "pending".
  attribute :participants do |object|
    actions = object.amplification_actions.group_by(&:user_id)
    object.amplification_participants.includes(:user).map do |ap|
      {
        id: ap.user.id,
        display_name: ap.user.display_name || ap.user.full_name,
        photo_url: ap.user.photo_url,
        participated_at: ap.created_at.iso8601,
        verification: verification(actions.fetch(ap.user_id, []))
      }
    end
  end

  attribute :verified_action_count do |object|
    object.amplification_actions.count(&:verified?)
  end

  # What the signed-in member can do on each network, and what they already did.
  attribute :my_options do |object, params|
    user = params[:current_user]
    user ? Amplification::Options.new(user, object, accounts: params[:accounts]).call : []
  end

  attribute :my_actions do |object, params|
    user = params[:current_user]
    next [] unless user

    object.amplification_actions.select { |action| action.user_id == user.id }.map { |action| AmplificationActionSerializer.call(action) }
  end

  def self.verification(actions)
    return "verified" if actions.any?(&:verified?)
    return "self_reported" if actions.any?(&:self_reported?)

    "pending"
  end

  attribute :current_user_participated do |object, params|
    if params[:current_user]
      object.user_participated?(params[:current_user])
    else
      false
    end
  end
end

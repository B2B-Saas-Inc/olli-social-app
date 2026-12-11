# frozen_string_literal: true

# A posting window with its one-sentence reading (spec 8.3, 12.3).
class PostingWindowSerializer
  include JSONAPI::Serializer

  set_type :posting_window
  attributes :name, :start_minute, :end_minute, :days, :timing_mode, :fixed_times, :max_posts, :min_gap_minutes,
             :platforms, :team_id, :position, :created_at, :updated_at

  attribute :team_name do |window|
    window.team&.name
  end

  attribute :sentence, &:sentence

  # Whether the person asking may post in it (spec 8.6 step 4), so the app can
  # warn before a time outside their windows is sent.
  attribute :open_to_you, if: proc { |_window, params| params&.dig(:user) } do |window, params|
    window.open_to?(params[:user])
  end
end

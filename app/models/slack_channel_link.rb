# frozen_string_literal: true

# One Slack channel and the olli workspace its requests act in. Slack::Team
# reads and writes these.
class SlackChannelLink < ApplicationRecord
  belongs_to :workspace
end

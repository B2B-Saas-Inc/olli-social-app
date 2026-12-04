# frozen_string_literal: true

module Social
  # A failure whose message is safe to show to the person who scheduled the post.
  class PublishError < StandardError; end
end

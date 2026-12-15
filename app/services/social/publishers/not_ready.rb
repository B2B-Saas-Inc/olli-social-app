# frozen_string_literal: true

module Social
  module Publishers
    # Raised when a network is still preparing a post. The send is not failed:
    # PublishSocialPostJob runs again after `wait`, so no worker sleeps on it.
    class NotReady < StandardError
      attr_reader :wait

      def initialize(wait)
        @wait = wait
        super("Not ready yet; checking again in #{wait.inspect}.")
      end
    end
  end
end

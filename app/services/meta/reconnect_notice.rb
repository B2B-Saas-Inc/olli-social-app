# frozen_string_literal: true

module Meta
  # What people are told when Facebook stops accepting a connection.
  class ReconnectNotice < ::Social::ReconnectNotice
    private

    def owner_message
      "Facebook stopped accepting your connection in #{@workspace.name}, so Olli Social can't publish to its " \
        "Pages. Scheduled posts for them will fail until you reconnect. " \
        "Open Settings > Integrations and choose Connect Facebook Pages."
    end

    def admin_message
      "#{owner_name}'s Facebook connection in #{@workspace.name} stopped working, including its Pages. " \
        "Ask them to reconnect it in Settings > Integrations."
    end
  end
end

# frozen_string_literal: true

module Slack
  # A link from Slack to something that belongs to a workspace. The web app keeps
  # the current workspace in the browser rather than in the path, so the link
  # names it and the app switches to it before showing the page.
  module WebAppLink
    def self.to(path, workspace_id:)
      uri = URI.parse("#{ENV.fetch("FRONTEND_URL", "https://app.ollisocial.com")}#{path}")
      uri.query = [uri.query, { workspace: workspace_id }.to_query].compact.join("&")
      uri.to_s
    end
  end
end

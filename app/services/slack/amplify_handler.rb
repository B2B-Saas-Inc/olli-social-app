# frozen_string_literal: true

module Slack
  # The Amplify button on an amplification message, and the modal it opens.
  # The modal lists what the clicker can do through their own accounts;
  # nothing is sent until they submit it.
  class AmplifyHandler
    def initialize(integration)
      @integration = integration
      @workspace = integration.workspace
    end

    # Opens the form, or a notice saying why not. Slack's trigger lasts three
    # seconds, so this does only the lookups the form needs.
    def open(payload, post_id)
      post = @workspace.amplification_posts.find_by(id: post_id)
      member = MemberLookup.new(@integration, @workspace).call(payload.dig("user", "id"))
      ApiClient.new(@integration).post("views.open", body: { trigger_id: payload["trigger_id"], view: view_for(post, member) })
      {}
    rescue ApiClient::SlackApiError, Faraday::Error, JSON::ParserError => e
      Rails.logger.warn("[Slack::AmplifyHandler] Could not open the amplify form: #{e.class}")
      {}
    end

    # The answer to the form's submission: the modal updated with what was sent.
    def self.submit(team, payload)
      post_id = JSON.parse(payload.dig("view", "private_metadata").to_s)["post_id"]
      connection = team.connections.find { |c| c.refusal.nil? && c.integration.workspace.amplification_posts.exists?(id: post_id) }
      return update(AmplifyForm.notice("This amplification is no longer in olli.")) unless connection

      new(connection.integration).submit(payload, post_id)
    rescue JSON::ParserError
      {}
    end

    def submit(payload, post_id)
      post = @workspace.amplification_posts.find(post_id)
      member = MemberLookup.new(@integration, @workspace).call(payload.dig("user", "id"))
      unless member && SlackAmplification.amplify_allowed?(@workspace, member)
        return self.class.update(AmplifyForm.notice("Amplification is not available to you in #{@workspace.name}."))
      end

      picked, comment = AmplifyForm.choices(payload.dig("view", "state", "values") || {})
      if picked.any? { |_, kind| kind == "comment" } && comment.nil?
        return { response_action: "errors", errors: { AmplifyForm::COMMENT_BLOCK => "Write a comment, or untick Comment." } }
      end

      request = Amplification::Request.new(member, post, source: "slack")
      lines = picked.map { |platform, kind| send_one(request, platform, kind, comment) }
      self.class.update(AmplifyForm.result(lines.presence || ["Nothing was ticked, so nothing was sent."]))
    end

    def self.update(view)
      { response_action: "update", view: view }
    end

    private

    def view_for(post, member)
      if post.nil?
        AmplifyForm.notice("This amplification is no longer in olli.")
      elsif member.nil?
        AmplifyForm.notice("olli could not match your Slack account to a member of #{@workspace.name}. " \
                           "Use the same email in both, or open the post in olli.")
      elsif !SlackAmplification.amplify_allowed?(@workspace, member)
        AmplifyForm.notice("Amplification is not available to you in #{@workspace.name}.")
      else
        AmplifyForm.view(post, Amplification::Options.new(member, post).call)
      end
    end

    def send_one(request, platform, kind, comment)
      network = Amplification::Options::NETWORK_NAMES.fetch(platform, platform)
      label = AmplifyForm::LABELS.fetch(kind, kind)
      if kind == "self_report"
        request.self_report(platform: platform)
        return "#{network}: recorded as self-reported"
      end

      request.act(platform: platform, kind: kind, body: (comment if kind == "comment"))
      "#{network}: #{label} sent"
    rescue Amplification::Request::Refused => e
      "#{network}: #{label} not sent. #{e.message}"
    end
  end
end

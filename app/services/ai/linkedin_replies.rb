# frozen_string_literal: true

module Ai
  # A reply in a LinkedIn conversation. It reaches another person, so
  # SocialPublishing holds it until the user confirms, like a new post. It is only
  # ever sent as the signed-in member: a teammate's connection is never borrowed,
  # as in the messaging endpoint.
  module LinkedinReplies
    KIND = "linkedin_reply"

    REPLY_DESCRIPTION = "Prepare a reply in a LinkedIn messaging conversation, from your own connected " \
                        "LinkedIn account. This does not send. The user is shown the exact text under " \
                        "your reply. Ask them to reply \"confirm\", then call confirm_publish. Never say " \
                        "it has been sent until confirm_publish succeeds."

    NEEDS_CHAT = "Sending a LinkedIn message from the assistant needs a chat conversation, so the user " \
                 "can check it and confirm it."

    NO_ANSWER = "LinkedIn did not answer. Check the conversation before trying again."

    # The id becomes part of a LinkedIn URL, so it may not contain anything that
    # would point the request elsewhere.
    CONVERSATION_ID = /\A[A-Za-z0-9_\-:=+]+\z/

    # input: :conversation_id and :message.
    def prepare_reply(input)
      thread = input[:conversation_id].to_s
      content = input[:message].to_s
      _, problem = reply_connection(thread, content)
      return failure(problem) if problem
      return failure(NEEDS_CHAT) unless @pending

      @pending.add("kind" => KIND, "thread_id" => thread, "content" => content)

      {
        success: true,
        sent: false,
        confirmation_required: true,
        preview: { content: content },
        message: "Nothing has been sent. The message is shown to the user under your reply. " \
                 "Ask them to reply \"confirm\" to send it, and end your turn."
      }
    end

    private

    # Sends one confirmed reply, checking everything again.
    def deliver_reply(post)
      integration, problem = reply_connection(post["thread_id"], post["content"])
      return failure(problem) if problem

      sent = ::Linkedin::MessagingService.new(integration: integration)
                                         .send_reply(conversation_id: post["thread_id"], message: post["content"])

      { success: true, sent: true, sent_at: sent.dig(:message, :sent_at),
        message: "Reply sent to LinkedIn conversation #{post["thread_id"]}." }
    rescue ::Linkedin::MessagingService::MessagingError => e
      failure(e.message)
    rescue Faraday::Error, JSON::ParserError => e
      # The request may have reached LinkedIn, so do not invite a blind retry.
      Rails.logger.error("[Avatar] LinkedIn reply failed: #{e.class}: #{e.message}")
      failure(NO_ANSWER)
    end

    # The user's own connection, if they may send this: [integration, nil] or
    # [nil, reason]. The same gates as the messaging endpoint.
    def reply_connection(thread, content)
      problem = reply_access_problem
      return [nil, problem] if problem

      integration = @workspace.integrations.find_by(platform: "linkedin", user: @user, status: :active)
      return [nil, "Connect your own LinkedIn account to send messages."] unless integration
      return [nil, "That is not a LinkedIn conversation ID."] unless thread.match?(CONVERSATION_ID)
      return [nil, "The reply needs some text."] if content.blank?

      [integration, nil]
    end

    def reply_access_problem
      return "You are not an active member of this workspace." unless @user.member_of?(@workspace)

      unless FeatureFlagService.flags_for(workspace: @workspace, user: @user)["social_inbox"] == true
        return "The social inbox is not enabled for this workspace."
      end

      UsageEnforcementService.new(@workspace).check_feature_access!(:linkedin_messaging)
      nil
    rescue UsageEnforcementService::FeatureNotAvailableError => e
      e.message
    end
  end
end

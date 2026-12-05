# frozen_string_literal: true

# A chat with the assistant, for tools that wait for the user's confirmation.
# The including group provides workspace, user and run_tool.
RSpec.shared_context "with an assistant chat" do
  let(:conversation) { create(:ai_conversation, workspace: workspace, user: user) }
  let(:turns) { [] }

  # The user's next message, which the tools then answer.
  def say(text)
    turns.push(conversation.ai_messages.create!(role: "user", content: text, created_at: next_instant)).last
  end

  def next_instant
    last = conversation.ai_messages.maximum(:created_at)
    last ? [Time.current, last + 0.001].max : Time.current
  end

  def turn
    turns.last || say("Please publish this")
  end

  def publishing
    Ai::SocialPublishing.new(workspace: workspace, user: user, conversation: conversation, turn: turn)
  end

  # What AvatarService does when it saves the reply.
  def show_preview
    notice = publishing.preview_notice
    publishing.preview_shown!
    notice
  end

  def confirm(reply = "publish")
    say(reply)
    run_tool(:confirm_publish)
  end
end

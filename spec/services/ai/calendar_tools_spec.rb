# frozen_string_literal: true

require "rails_helper"

# The avatar's calendar tools are defined twice, in the registry the chat uses
# and in the older AvatarTools dispatcher. Both must behave the same.
RSpec.shared_examples "the avatar calendar tools" do
  include ActiveSupport::Testing::TimeHelpers

  include_context "with an assistant chat"

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:colleague) { member_of(workspace) }
  let(:later) { 2.days.from_now.change(usec: 0) }

  def event_for(owner, **attributes)
    workspace.calendar_events.create!(user: owner, title: "Launch", content: "First version",
                                      platform: "linkedin", scheduled_for: later, **attributes)
  end

  def account_for(owner, **attributes)
    create(:social_account, workspace: workspace, user: owner, **attributes)
  end

  def make_admin(someone)
    someone.workspace_memberships.find_by!(workspace: workspace).update!(role: :admin)
  end

  def expect_untouched(event, message, tool: :update_calendar_event, **input)
    before = CalendarEvent.find(event.id).attributes

    result = run_tool(tool, event_id: event.id, **input)

    expect(result).to include(success: false, errors: [include(message)])
    expect(CalendarEvent.find(event.id).attributes).to eq(before)
  end

  def update_event(event, **input)
    run_tool(:update_calendar_event, event_id: event.id, **input)
  end

  def delete_event(event)
    run_tool(:delete_calendar_event, event_id: event.id)
  end

  def update_content(event, content = "Second version", **more)
    run_tool(:update_calendar_event, event_id: event.id, content: content, **more)
  end

  def expect_refused(result, event, message)
    expect(result).to include(success: false, errors: [include(message)])
    expect(event.reload).to have_attributes(content: "First version", title: "Launch")
  end

  describe "create_calendar_event" do
    it "saves the content" do
      result = run_tool(:create_calendar_event, title: "Launch", content: "We shipped",
                                                scheduled_for: later.iso8601)

      expect(result).to include(success: true)
      expect(workspace.calendar_events.sole).to have_attributes(content: "We shipped", user: user,
                                                                platform: "linkedin")
    end

    it "does not need content" do
      result = run_tool(:create_calendar_event, title: "Launch", scheduled_for: later.iso8601)

      expect(result).to include(success: true)
      expect(workspace.calendar_events.sole.content).to be_nil
    end
  end

  describe "update_calendar_event" do
    it "changes the content" do
      event = event_for(user)

      result = update_content(event)

      expect(result).to include(success: true)
      expect(event.reload.content).to eq("Second version")
    end

    it "lets a workspace admin change a colleague's planning entry" do
      make_admin(user)
      event = event_for(colleague)

      expect(update_content(event)).to include(success: true)
      expect(event.reload.content).to eq("Second version")
    end

    it "refuses to change a colleague's content for a member" do
      event = event_for(colleague)

      expect_refused(update_content(event, title: "Renamed"), event, "your own calendar events")
    end

    {
      "retitle" => { title: "Renamed" },
      "reschedule" => { scheduled_for: 5.days.from_now.iso8601 },
      "change the platform of" => { platform: "twitter" },
      "clear the content of" => { content: "" }
    }.each do |action, input|
      it "refuses to let a member #{action} a colleague's event" do
        expect_untouched(event_for(colleague), "your own calendar events", **input)
      end
    end

    it "refuses to let a member move a colleague's event to a campaign" do
      campaign = create(:campaign, workspace: workspace)

      expect_untouched(event_for(colleague), "your own calendar events", campaign_id: campaign.id)
    end

    it "lets a workspace admin retitle and reschedule a colleague's planning entry" do
      make_admin(user)
      event = event_for(colleague)

      result = update_event(event, title: "Renamed", scheduled_for: (later + 1.day).iso8601)

      expect(result).to include(success: true)
      expect(event.reload).to have_attributes(title: "Renamed", scheduled_for: later + 1.day)
    end

    it "does not treat unchanged content as a change to the post" do
      make_admin(user)
      event = event_for(colleague, social_account: account_for(colleague))

      result = update_content(event, "First version", title: "Renamed")

      expect(result).to include(success: true)
      expect(event.reload.title).to eq("Renamed")
    end

    context "with an event that publishes to a social account" do
      it "changes the content of a scheduled post to the user's own profile once confirmed" do
        event = event_for(user, social_account: account_for(user, name: "Ada"))

        prepared = update_content(event)

        expect(prepared).to include(success: true, saved: false, confirmation_required: true)
        expect(event.reload.content).to eq("First version")
        expect(show_preview).to include("Not saved yet", "New text for the scheduled post to Ada",
                                        "Second version", "Reply **confirm** to save it")

        expect(confirm("confirm")).to include(success: true, saved: true)
        expect(event.reload).to have_attributes(content: "Second version", status: "scheduled",
                                                scheduled_for: later)
      end

      it "saves a new title together with the confirmed text, not before" do
        event = event_for(user, social_account: account_for(user))

        update_content(event, title: "Renamed")

        expect(event.reload.title).to eq("Launch")
        expect(show_preview).to include("New calendar title: Renamed")
        confirm("confirm")
        expect(event.reload).to have_attributes(title: "Renamed", content: "Second version")
      end

      it "keeps only the latest new text for an event" do
        event = event_for(user, social_account: account_for(user))
        update_content(event)
        update_content(event, "Third version")

        expect(show_preview).to include("Third version")
        expect(show_preview).not_to include("Second version")
        confirm("confirm")
        expect(event.reload.content).to eq("Third version")
      end

      it "leaves the text alone when the reply is not a confirmation" do
        event = event_for(user, social_account: account_for(user))
        update_content(event)
        show_preview

        expect(confirm("Actually, leave it")[:error]).to include("not a confirmation")
        expect(event.reload.content).to eq("First version")
      end

      it "does not save in the turn that wrote the text" do
        event = event_for(user, social_account: account_for(user))
        update_content(event)

        expect(run_tool(:confirm_publish)[:error]).to include("has not seen")
        expect(event.reload.content).to eq("First version")
      end

      it "does not overwrite text edited after the preview" do
        event = event_for(user, social_account: account_for(user))
        update_content(event)
        show_preview
        event.update!(content: "Edited in the calendar")

        expect(confirm("confirm")[:error]).to include("changed after you saw")
        expect(event.reload.content).to eq("Edited in the calendar")
      end

      it "does not save once the post has started sending" do
        event = event_for(user, social_account: account_for(user))
        update_content(event)
        show_preview
        event.update_columns(status: CalendarEvent.statuses[:publishing])

        expect(confirm("confirm")[:error]).to include("being published")
        expect(event.reload.content).to eq("First version")
      end

      it "checks again at confirmation that the user may still change the event" do
        make_admin(user)
        event = event_for(colleague, social_account: account_for(colleague, account_type: "organization"))
        update_content(event)
        show_preview
        user.workspace_memberships.find_by!(workspace: workspace).update!(role: :member)

        expect(confirm("confirm")[:error]).to include("your own calendar events")
        expect(event.reload.content).to eq("First version")
      end

      it "reports a post removed after the preview" do
        event = event_for(user, social_account: account_for(user))
        update_content(event)
        show_preview
        event.destroy!

        expect(confirm("confirm")[:error]).to include("was removed")
      end

      it "changes only the title at once" do
        event = event_for(user, social_account: account_for(user))

        expect(update_content(event, "First version", title: "Renamed")).to include(success: true)
        expect(event.reload.title).to eq("Renamed")
      end

      it "refuses once the post is live" do
        event = event_for(user, social_account: account_for(user), status: :published)

        expect_refused(update_content(event), event, "already live")
      end

      it "refuses while the post is being published" do
        event = event_for(user, social_account: account_for(user), status: :publishing)

        expect_refused(update_content(event), event, "being published")
      end

      it "refuses a workspace admin editing what goes out under a colleague's profile" do
        make_admin(user)
        event = event_for(colleague, social_account: account_for(colleague, name: "Grace"))

        expect_refused(update_content(event), event, "You cannot change posts for Grace")
      end

      it "refuses when the event's creator cannot post as the account" do
        make_admin(user)
        event = event_for(colleague, social_account: account_for(user))

        expect_refused(update_content(event), event, "cannot post as")
      end

      %w[scheduled published failed].each do |status|
        it "leaves the time and network of a #{status} post to the Calendar" do
          event = event_for(user, social_account: account_for(user), status: status)

          [{ scheduled_for: (later + 1.day).iso8601 }, { platform: "twitter" }].each do |input|
            expect(update_event(event, **input)).to include(success: false, error: include("in the Calendar"))
          end
          expect(event.reload).to have_attributes(scheduled_for: later, platform: "linkedin", status: status)
        end
      end

      it "still retitles a live post" do
        event = event_for(user, social_account: account_for(user), status: :published)

        expect(update_event(event, title: "Renamed")).to include(success: true)
        expect(event.reload.title).to eq("Renamed")
      end

      it "keeps the title of a live occurrence in a series" do
        series = create(:recurrence_series, workspace: workspace)
        event = event_for(user, social_account: account_for(user), status: :published,
                                recurrence_series: series, occurrence_index: 0)

        expect_untouched(event, "already live", title: "Renamed")
      end

      it "refuses any change while the post is being published" do
        event = event_for(user, social_account: account_for(user), status: :publishing)

        expect_untouched(event, "being published", title: "Renamed")
      end

      it "leaves a failed post alone when only its title changes" do
        event = event_for(user, social_account: account_for(user), status: :failed, publish_error: "Rejected")

        expect(update_event(event, title: "Renamed")).to include(success: true)
        expect(event.reload).to have_attributes(status: "failed", publish_error: "Rejected")
      end

      it "reports what the network would reject" do
        event = event_for(user, social_account: account_for(user, platform: "twitter"))

        result = update_content(event, "x" * 5_000)

        expect(result).to include(success: false)
        expect(event.reload.content).to eq("First version")
      end
    end
  end

  describe "delete_calendar_event" do
    def expect_deleted(event)
      expect(delete_event(event)).to include(success: true)
      expect(CalendarEvent.exists?(event.id)).to be(false)
    end

    it "deletes the user's own event" do
      expect_deleted(event_for(user))
    end

    it "lets a workspace admin delete a colleague's post" do
      make_admin(user)

      expect_deleted(event_for(colleague, social_account: account_for(colleague)))
    end

    it "refuses to let a member delete a colleague's event" do
      expect_untouched(event_for(colleague), "your own calendar events", tool: :delete_calendar_event)
    end

    it "refuses to let a member delete a post going out from a colleague's profile" do
      event = event_for(colleague, social_account: account_for(colleague))

      expect_untouched(event, "your own calendar events", tool: :delete_calendar_event)
    end

    it "refuses while the post is being published" do
      event = event_for(user, social_account: account_for(user), status: :publishing)

      expect_untouched(event, "being published", tool: :delete_calendar_event)
    end

    it "deletes a live post's entry for its creator" do
      expect_deleted(event_for(user, social_account: account_for(user), status: :published))
    end

    it "deletes only the chosen occurrence of a series" do
      series = create(:recurrence_series, workspace: workspace)
      first, second = [0, 1].map { |index| event_for(user, recurrence_series: series, occurrence_index: index) }

      expect_deleted(first)
      expect(CalendarEvent.exists?(second.id)).to be(true)
    end
  end

  # The tool still sets attributes AmplificationPost does not have, so these
  # stop at the attributes it builds.
  describe "create_amplification_post" do
    def attributes_built(event, **input)
      built = nil
      allow(workspace.amplification_posts).to receive(:new) do |attributes|
        built = attributes
        instance_double(AmplificationPost, save: false, errors: ActiveModel::Errors.new(AmplificationPost.new))
      end
      run_tool(:create_amplification_post, calendar_event_id: event.id, **input)
      built
    end

    it "previews the event's content" do
      event = event_for(user, content: "word " * 100)

      expect(attributes_built(event)).to include(content_preview: event.content.truncate(200))
    end

    it "prefers a preview that was given" do
      expect(attributes_built(event_for(user), content_preview: "Read this")).to include(content_preview: "Read this")
    end

    it "adds the post to the queue" do
      pending "AmplificationPost has no calendar_event, message, status or created_by"

      result = run_tool(:create_amplification_post, calendar_event_id: event_for(user).id)

      expect(result).to include(success: true)
    end
  end
end

RSpec.describe Ai::AvatarToolRegistry, "#calendar_tools" do
  it_behaves_like "the avatar calendar tools" do
    def run_tool(name, **args)
      described_class.registry_for(user: user, workspace: workspace, conversation: conversation, turn: turn)
                     .find(name).call(args)
    end
  end

  describe Ai::AvatarTools do
    it_behaves_like "the avatar calendar tools" do
      def run_tool(name, **args)
        described_class.new(user: user, workspace: workspace, conversation: conversation, turn: turn)
                       .execute(name.to_s, args.stringify_keys)
      end
    end
  end
end

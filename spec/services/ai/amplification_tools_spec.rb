# frozen_string_literal: true

require "rails_helper"

# The avatar's amplification tools are defined twice, in the registry the chat
# uses and in the older AvatarTools dispatcher. Both must behave the same, and
# both must hold to the rules of the REST endpoints.
RSpec.shared_examples "the avatar amplification tools" do
  include_context "with every module on"

  let(:workspace) { create(:workspace) }
  let(:user) { member_of(workspace) }
  let(:colleague) { member_of(workspace) }

  before do
    # Specs of this kind keep queued jobs between examples.
    ActiveJob::Base.queue_adapter.enqueued_jobs.clear
    allow(PosthogService).to receive(:capture)
    subscribe(workspace)
  end

  def subscribe(workspace, **attributes)
    plan = SubscriptionPlan.find_or_create_by!(slug: "team") do |p|
      p.assign_attributes(name: "Team", price_per_user_cents: 2900, active: true, features: [], limits: {})
    end
    WorkspaceSubscription.create!(workspace: workspace, subscription_plan: plan, user_count: 1,
                                  price_per_user_cents: 2900, status: :active, **attributes)
  end

  def switch_off_amplify
    FeatureFlagOverride.create!(workspace: workspace, flag_name: "amplify", enabled: false)
  end

  def amplification(owner, **attributes)
    attributes = { original_post_id: "urn:li:share:1", platform: "linkedin",
                   content_preview: "We shipped" }.merge(attributes)
    workspace.amplification_posts.create!(submitted_by: owner, **attributes)
  end

  def published_event(owner, **attributes)
    attributes = { title: "Launch", content: "We shipped", platform: "linkedin", status: :published,
                   scheduled_for: 1.day.ago, external_post_id: "urn:li:share:7000",
                   external_post_url: "https://www.linkedin.com/feed/update/urn:li:share:7000/" }.merge(attributes)
    workspace.calendar_events.create!(user: owner, **attributes)
  end

  def create_from(event, **input)
    run_tool(:create_amplification_post, calendar_event_id: event.id, **input)
  end

  def expect_refused(result, message)
    expect(result).to include(success: false, errors: [include(message)])
  end

  def amplification_mail
    ActiveJob::Base.queue_adapter.enqueued_jobs.select { |job| job[:args].first == "AmplificationMailer" }
  end

  def expect_nothing_queued(result, message)
    expect_refused(result, message)
    expect(AmplificationPost.count).to eq(0)
    expect(Notification.count).to eq(0)
    expect(amplification_mail).to be_empty
  end

  describe "get_amplification_posts" do
    it "lists the queue, newest first" do
      older = amplification(colleague, created_at: 2.days.ago)
      newer = amplification(user, post_url: "https://x.com/olli/status/9", platform: "twitter",
                                  target_audience: "Founders")
      older.amplification_participants.create!(user: user)

      result = run_tool(:get_amplification_posts)

      expect(result[:total]).to eq(2)
      expect(result[:amplification_posts].pluck(:id)).to eq([newer.id, older.id])
      expect(result[:amplification_posts].first).to include(
        platform: "twitter", content_preview: "We shipped", target_audience: "Founders",
        post_url: "https://x.com/olli/status/9", submitted_by: user.display_name || user.email,
        participants_count: 0, current_user_participated: false
      )
      expect(result[:amplification_posts].last).to include(participants_count: 1, current_user_participated: true)
    end

    it "filters by platform and by submitter" do
      amplification(colleague)
      tweet = amplification(user, platform: "twitter")

      expect(run_tool(:get_amplification_posts, platform: "twitter")[:amplification_posts].pluck(:id)).to eq([tweet.id])
      expect(run_tool(:get_amplification_posts, user_id: user.id)[:amplification_posts].pluck(:id)).to eq([tweet.id])
    end

    it "matches nothing for a submitter that is not an ID" do
      amplification(user).update_columns(submitted_by_id: nil)

      expect(run_tool(:get_amplification_posts, user_id: "Grace")).to include(amplification_posts: [], total: 0)
    end

    it "counts every match when the list is limited" do
      3.times { amplification(user) }

      result = run_tool(:get_amplification_posts, limit: 2)

      expect(result[:amplification_posts].size).to eq(2)
      expect(result[:total]).to eq(3)
    end

    it "leaves out other workspaces" do
      other = create(:workspace)
      other.amplification_posts.create!(submitted_by: other.owner, original_post_id: "1", platform: "linkedin")

      expect(run_tool(:get_amplification_posts)).to include(amplification_posts: [], total: 0)
    end

    it "is closed while the amplify module is off" do
      amplification(user)
      switch_off_amplify

      result = run_tool(:get_amplification_posts)

      expect_refused(result, "not enabled")
      expect(result).not_to have_key(:amplification_posts)
    end
  end

  describe "join_amplification_post" do
    def join(post)
      run_tool(:join_amplification_post, amplification_post_id: post.id)
    end

    it "adds the user and tells the submitter" do
      post = amplification(colleague)

      result = join(post)

      expect(result).to include(success: true, participants_count: 1)
      expect(post.participants).to eq([user])
      expect(workspace.notifications.sole).to have_attributes(user: colleague,
                                                              notification_type: "amplification_completed")
      expect(PosthogService).to have_received(:capture).with(
        distinct_id: user.id, event: "amplification_joined",
        properties: { workspace_id: workspace.id, amplification_post_id: post.id }
      )
    end

    it "refuses a second join" do
      post = amplification(colleague)
      join(post)

      expect_refused(join(post), "already joined")
      expect(post.amplification_participants.count).to eq(1)
    end

    it "does not find a post of another workspace, or one that is not an ID" do
      other = create(:workspace)
      post = other.amplification_posts.create!(submitted_by: other.owner, original_post_id: "1", platform: "linkedin")

      expect_refused(join(post), "not found")
      expect_refused(run_tool(:join_amplification_post, amplification_post_id: "the launch one"), "not found")
      expect(AmplificationParticipant.count).to eq(0)
    end

    it "is closed while the amplify module is off" do
      post = amplification(colleague)
      switch_off_amplify

      expect_refused(join(post), "not enabled")
      expect(AmplificationParticipant.count).to eq(0)
    end
  end

  describe "create_amplification_post" do
    it "adds the published post to the queue under the network's post ID" do
      event = published_event(colleague)

      result = create_from(event)

      post = workspace.amplification_posts.sole
      expect(result).to include(success: true, amplification_post: include(id: post.id, platform: "linkedin"))
      expect(post).to have_attributes(submitted_by: user, platform: "linkedin",
                                      original_post_id: "urn:li:share:7000", post_url: event.external_post_url,
                                      content_preview: "We shipped", target_audience: nil)
      expect(PosthogService).to have_received(:capture).with(
        distinct_id: user.id, event: "amplification_submitted",
        properties: { workspace_id: workspace.id, platform: "linkedin", amplification_post_id: post.id }
      )
    end

    it "notifies every other active member and emails the submitter, as the REST endpoint does" do
      colleague
      create(:workspace_membership, workspace: workspace, status: :inactive)
      event = published_event(user)

      expect { create_from(event) }
        .to have_enqueued_job(NotificationEmailJob).twice
        .and have_enqueued_mail(AmplificationMailer, :submission_confirmation).once

      requests = workspace.notifications.where(notification_type: "amplification_request")
      expect(requests.map(&:user)).to contain_exactly(workspace.owner, colleague)

      # The queued job checks the email preference (on by default) and sends the request.
      expect { requests.each { |notification| NotificationEmailJob.perform_now(notification.id) } }
        .to change(ActionMailer::Base.deliveries, :count).by(2)
      expect(ActionMailer::Base.deliveries.last(2)).to all(have_attributes(subject: start_with("Your team needs your help amplifying")))
      expect(ActionMailer::Base.deliveries.last(2).flat_map(&:to)).to contain_exactly(workspace.owner.email, colleague.email)
    end

    it "has the model confirm with the user before it notifies the workspace" do
      expect(definition(:create_amplification_post)[:description])
        .to include("notifies every other active workspace member", "Confirm with the user before calling")
    end

    it "takes the note to teammates as content_preview, and the platform from the event" do
      parameters = definition(:create_amplification_post)[:parameters]

      expect(parameters[:properties].keys.map(&:to_s))
        .to contain_exactly("calendar_event_id", "content_preview", "target_audience", "post_url")
      expect(parameters[:required].map(&:to_s)).to eq(["calendar_event_id"])
    end

    it "previews the start of a long post" do
      event = published_event(user, content: "word " * 100)

      create_from(event)

      expect(workspace.amplification_posts.sole.content_preview).to eq(event.content.truncate(200))
    end

    it "prefers the preview, link and audience that were given" do
      create_from(published_event(user), content_preview: "Read this", post_url: "https://lnkd.in/abc",
                                         target_audience: "Founders")

      expect(workspace.amplification_posts.sole).to have_attributes(
        content_preview: "Read this", post_url: "https://lnkd.in/abc", target_audience: "Founders"
      )
    end

    it "uses the LinkedIn ID of a post recorded before external IDs" do
      event = published_event(user, external_post_id: nil, external_post_url: nil,
                                    linkedin_post_id: "urn:li:ugcPost:42")

      create_from(event)

      expect(workspace.amplification_posts.sole).to have_attributes(original_post_id: "urn:li:ugcPost:42",
                                                                    post_url: nil)
    end

    it "refuses an event that has not been published" do
      event = published_event(user, status: :scheduled, scheduled_for: 1.day.from_now)

      expect_nothing_queued(create_from(event), "has not been published")
    end

    it "refuses an event with no post on a network" do
      event = published_event(user, external_post_id: nil, external_post_url: nil)

      expect_nothing_queued(create_from(event), "has not been published")
    end

    it "refuses a platform that cannot be amplified" do
      event = published_event(user, platform: "slack")

      expect_nothing_queued(create_from(event), "Platform")
    end

    it "does not find an event of another workspace, or one that is not an ID" do
      other = create(:workspace)
      event = other.calendar_events.create!(user: other.owner, title: "Theirs", scheduled_for: 1.day.ago,
                                            status: :published, external_post_id: "1", platform: "linkedin")

      expect_nothing_queued(create_from(event), "not found")
      expect_nothing_queued(run_tool(:create_amplification_post, calendar_event_id: "the launch"), "not found")
    end

    it "refuses without a subscription that grants access" do
      workspace.workspace_subscription.update!(status: :canceled, manual_override: true)

      expect_nothing_queued(create_from(published_event(user)), "subscription")
    end

    it "is closed while the amplify module is off" do
      switch_off_amplify

      expect_nothing_queued(create_from(published_event(user)), "not enabled")
    end
  end

  context "without an active membership" do
    let(:user) do
      create(:user).tap do |person|
        create(:workspace_membership, workspace: workspace, user: person, status: :inactive)
      end
    end

    it "refuses every tool, as AmplificationPostPolicy does for the REST endpoints" do
      post = amplification(colleague)

      expect_refused(run_tool(:get_amplification_posts), "permission")
      expect_refused(run_tool(:join_amplification_post, amplification_post_id: post.id), "permission")
      expect_refused(create_from(published_event(colleague)), "membership")
      expect(AmplificationPost.sole).to eq(post)
      expect(AmplificationParticipant.count).to eq(0)
      expect(amplification_mail).to be_empty
    end
  end

  describe "tool parameters" do
    it "filters the queue by platform and submitter, which it can, and not by a status posts do not have" do
      expect(definition(:get_amplification_posts)[:parameters][:properties].keys.map(&:to_s))
        .to contain_exactly("platform", "user_id", "limit")
    end
  end
end

RSpec.describe Ai::AvatarToolRegistry, "#amplification_tools" do
  it_behaves_like "the avatar amplification tools" do
    def run_tool(name, **args)
      described_class.registry_for(user: user, workspace: workspace).find(name).call(args)
    end

    def definition(name)
      described_class.registry_for(user: user, workspace: workspace).find(name).to_openai_format[:function]
    end
  end

  describe Ai::AvatarTools do
    it_behaves_like "the avatar amplification tools" do
      def run_tool(name, **args)
        described_class.new(user: user, workspace: workspace).execute(name.to_s, args.stringify_keys)
      end

      def definition(name)
        described_class.new(user: user, workspace: workspace).tool_definitions
                       .find { |tool| tool[:name] == name.to_s }
      end
    end
  end
end

# frozen_string_literal: true

require "rails_helper"

# Two requests for the next open slot at the same moment, each on its own
# connection, take different slots (Posting::Slots.booking). Truncation,
# because threads cannot see rows inside the suite's transaction.
RSpec.describe "Booking the next open slot", :truncation, type: :request do
  include_context "with every module on"

  let(:workspace) { create(:workspace, time_zone: "America/New_York") }
  let(:member) { member_of(workspace) }
  let(:base) { "/v1/workspaces/#{workspace.slug}" }
  let(:account) { create(:social_account, workspace: workspace, user: member) }

  before do
    # Every day and hour, at most two posts an hour apart, so each slot taken moves the next.
    PostingWindow.create!(workspace: workspace, position: 0, name: "All day", start_minute: 0, end_minute: 1425,
                          days: (0..6).to_a, platforms: %w[linkedin], timing_mode: "spread", max_posts: 2, min_gap_minutes: 60)
  end

  def request_in_thread(params, sent_headers)
    Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.post("#{base}/social_posts", params: params, headers: sent_headers, as: :json)
      session.response.status
    end
  end

  # Waiting lets the threads load code (a blocked wait here can deadlock the
  # suite), and gives up rather than hanging the run.
  def statuses_of(*threads)
    finished = ActiveSupport::Dependencies.interlock.permit_concurrent_loads { threads.map { |t| t.join(60) } }
    raise "a request never finished" unless finished.all?

    threads.map(&:value)
  end

  it "gives two simultaneous requests different slots" do
    sent_headers = auth_headers_for(member)
    params = { social_account_ids: [account.id], content: "Hello", scheduled_for: "next_open_slot" }
    arrived = Queue.new
    held = false
    # Holds the first request after it has chosen its slot and before it saves.
    allow_any_instance_of(Social::Composer).to receive(:call).and_wrap_original do |original, *args, **options| # rubocop:disable RSpec/AnyInstance
      unless held
        held = true
        arrived << true
        sleep 1
      end
      original.call(*args, **options)
    end

    first = request_in_thread(params, sent_headers)
    expect(arrived.pop(timeout: 30)).to be(true), "the first request never chose a slot"
    second = request_in_thread(params, sent_headers)

    expect(statuses_of(first, second)).to eq([201, 201])
    times = CalendarEvent.where(social_account: account).order(:scheduled_for).pluck(:scheduled_for)
    expect(times.size).to eq(2)
    expect(times.last - times.first).to be >= 60.minutes
  end

  it "still schedules one request for several accounts at the same slot" do
    other = create(:social_account, workspace: workspace, user: member, platform_name: "linkedin")

    post "#{base}/social_posts", params: { social_account_ids: [account.id, other.id], content: "Hello", scheduled_for: "next_open_slot" },
                                 headers: auth_headers_for(member), as: :json

    expect(response).to have_http_status(:created)
    expect(CalendarEvent.where(social_account: [account, other]).distinct.pluck(:scheduled_for).size).to eq(1)
  end
end

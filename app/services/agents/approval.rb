# frozen_string_literal: true

module Agents
  # A person's decision on a draft the agents wrote for them. Nothing the
  # agents write is scheduled or published before this.
  #
  # Approving schedules the draft on its author's account for the draft's
  # network: at the time the person picks, else the scheduling agent's
  # suggested time while it is still free, else the next open posting slot.
  # The post goes out under the author's name, so only the author approves it
  # (DraftPolicy#approve?). Rejecting leaves it a draft its author can edit.
  class Approval
    class Refused < StandardError; end

    # Times in the past by more than this are refused, as in Social::Composer.
    PAST_TOLERANCE = Social::Composer::PAST_TOLERANCE

    attr_reader :warnings, :scheduled_for

    def initialize(draft, user:)
      @draft = draft
      @user = user
      @warnings = []
    end

    # at: an ISO 8601 time, "next_open_slot", or nil for the suggested time.
    # social_account_id: one of the author's accounts on the draft's network;
    # nil takes their personal profile, or else the first.
    def approve!(at: nil, social_account_id: nil)
      check_waiting!
      account = account_for(social_account_id)
      events = ::Posting::Slots.booking(@draft.workspace) do
        @scheduled_for = time_for(at, account)
        compose(account).tap { decide!("approved", scheduled_for: @scheduled_for) }
      end
      ReviewSignal.record(@draft, reviewer: @user, approved: true)
      events
    end

    def reject!(note: nil)
      check_waiting!
      decide!("rejected", note: note.to_s.strip.presence)
      ReviewSignal.record(@draft, reviewer: @user, approved: false)
      @draft
    end

    # Marks a waiting draft approved when its author schedules or publishes it
    # themselves from Compose or Drafts.
    def self.mark_scheduled(draft, user:, scheduled_for:)
      return unless draft.approval_state == "waiting" && draft.agent_written?

      new(draft, user: user).send(:decide!, "approved", scheduled_for: scheduled_for)
      ReviewSignal.record(draft, reviewer: user, approved: true)
    end

    private

    def check_waiting!
      raise Refused, "This draft is not waiting for approval." unless @draft.approval_state == "waiting"
      raise Refused, "Only drafts the agents wrote are approved here." unless @draft.agent_written?
    end

    def accounts
      @accounts ||= ::SocialAccount.destinations_for(@user, @draft.workspace).status_active
                                   .where(user_id: @draft.user_id, platform: @draft.platform).order(:created_at).to_a
                                   .sort_by { |account| account.account_type == "personal" ? 0 : 1 }
    end

    def account_for(id)
      account = id.present? ? accounts.find { |candidate| candidate.id == id.to_s } : accounts.first
      return account if account
      raise Refused, "That account isn't one this post can go to." if id.present?

      raise Refused, "Connect your #{Platforms.spec(@draft.platform).name} account to schedule this post."
    rescue ArgumentError
      raise Refused, "Connect an account for this network to schedule this post."
    end

    def time_for(at, account)
      return next_slot!(account) if at.to_s == "next_open_slot"
      return picked(at) if at.present?

      suggested(account) || next_slot!(account)
    end

    def picked(at)
      time = Time.iso8601(at.to_s)
      raise Refused, "Pick a time in the future." if time < PAST_TOLERANCE.ago

      time
    rescue ArgumentError
      raise Refused, "That time isn't valid."
    end

    # The scheduling agent's time, while it is ahead and no post on the account
    # has taken it since.
    def suggested(account)
      at = @draft.schedule_suggestion.to_h["at"]
      return unless at

      time = Time.iso8601(at)
      return time if time > 1.minute.from_now && free?(account, time)

      @warnings << { code: "suggestion_taken",
                     message: "Its suggested time has passed or was taken, so it goes out at the next open slot." }
      nil
    rescue ArgumentError
      nil
    end

    def free?(account, time)
      ::Social::MinGap.check!(account, time)
      true
    rescue ::Social::MinGap::Violation
      false
    end

    def next_slot!(account)
      slot = ::Posting::Slots.new(workspace: @draft.workspace, account_ids: [account.id], author: @draft.user).next_slot
      raise Refused, "There's no open posting slot in the next four weeks. Pick a time instead." unless slot

      slot[:at]
    end

    def compose(account)
      version = @draft.version_for(account.platform)
      composer = ::Social::Composer.new(workspace: @draft.workspace, user: @user)
      events = composer.call(
        account_ids: [account.id], content: version[:content], scheduled_for: @scheduled_for.iso8601,
        media_items: version[:media_items], link_settings: @draft.link_settings.presence, campaign: @draft.workspace_campaign,
        versions: { account.platform => version.slice(:replies, :alt_text, :title, :visibility, :made_for_kids, :thumbnail_asset_id) },
        attributes: { draft_id: @draft.id }
      )
      @warnings.concat(composer.warnings)
      events
    end

    def decide!(state, scheduled_for: nil, note: nil)
      @draft.update!(approval_state: state, approved_by: @user, approval_decided_at: Time.current, approval_note: note,
                     scheduled_for: scheduled_for || @draft.scheduled_for)
    end
  end
end

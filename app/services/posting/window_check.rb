# frozen_string_literal: true

module Posting
  # The outside-window rule (spec 8.5), run on the server whenever a post's
  # time is set: Compose, Drafts, Calendar, the API, MCP, the Avatar and
  # automations. With no windows set, any time is allowed.
  #
  #   policy        non-admin                  admin
  #   warn          scheduled, with warning    scheduled, with warning
  #   admins_only   refused, 403               scheduled, with warning
  #   block         refused, 422               refused, 422
  class WindowCheck
    CODE = "outside_posting_window"
    WARNING_TEXT = "This time is outside your posting windows. It will still be scheduled."

    # Raised when the policy refuses the time. status is :forbidden or :unprocessable_content.
    class Refused < StandardError
      attr_reader :status, :window_ids

      def initialize(message, status:, window_ids:)
        @status = status
        @window_ids = window_ids
        super(message)
      end

      def code = CODE
    end

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    # Returns nil when every time is inside an eligible window, a warning hash
    # ({ code:, message:, window_ids: }) when the policy allows it, or raises
    # Refused.
    def call(times:, account_ids:)
      times = Array(times).compact
      return if times.empty? || !@workspace.posting_windows.exists? || !module_on?

      slots = Slots.new(workspace: @workspace, account_ids: account_ids, author: @user)
      eligible = slots.eligible_windows
      outside = times.reject { |time| inside?(time, eligible) }
      return if outside.empty?

      window_ids = eligible.map(&:id)
      policy = Settings.new(@workspace).policy
      refuse!(policy, outside, window_ids)
      { code: CODE, message: warning_message(outside, times), window_ids: window_ids }
    end

    private

    def inside?(time, windows)
      local = time.in_time_zone(@workspace.tz)
      weekday = (local.wday + 6) % 7
      minute = (local.hour * 60) + local.min
      windows.any? { |window| window.on?(weekday) && window.covers?(minute) }
    end

    def refuse!(policy, outside, window_ids)
      if policy == "block"
        raise Refused.new("#{describe(outside)} outside your posting windows, and posts cannot be scheduled outside them.",
                          status: :unprocessable_content, window_ids: window_ids)
      end
      return unless policy == "admins_only" && !admin?

      raise Refused.new("#{describe(outside)} outside your posting windows. Only an admin can schedule a post outside them.",
                        status: :forbidden, window_ids: window_ids)
    end

    def warning_message(outside, times)
      return WARNING_TEXT if times.one?

      "#{outside.size} of these #{times.size} times are outside your posting windows. They will still be scheduled."
    end

    def describe(outside)
      outside.one? ? "This time is" : "#{outside.size} of these times are"
    end

    # Windows apply only while the posting_windows module is on for the workspace.
    def module_on?
      FeatureFlagService.flags_for(workspace: @workspace, user: @user)["posting_windows"] == true
    end

    def admin?
      @user.superadmin? || @user.admin_of?(@workspace)
    end
  end
end

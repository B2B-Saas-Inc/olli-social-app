# frozen_string_literal: true

module Ai
  # The avatar's posting-window tools (spec 13.3). They apply what the REST
  # endpoints apply: the posting_windows module flag, PostingWindowPolicy,
  # PostingWindow, Posting::Settings and Posting::Slots. Window edits run
  # directly and report what they did.
  class PostingTools
    WINDOWS_DESCRIPTION = "List the workspace's posting windows: when posts may go out, each with a one-sentence " \
                          "reading, plus the rules across all windows (minimum gap, what it is counted on, and " \
                          "what happens outside a window). Times are in the workspace's time zone."
    CREATE_DESCRIPTION = "Add a posting window (admins only). Times are 24-hour HH:MM in the workspace's time zone, " \
                         "in 15-minute steps; the end must be after the start, on the same day. Either give " \
                         "fixed_times (post at set times) or timing_mode \"spread\" with max_posts and " \
                         "min_gap_minutes. Overlaps and set times outside the hours are saved with a warning."
    UPDATE_DESCRIPTION = "Change a posting window (admins only). Give only what changes. Same formats as " \
                         "create_posting_window."
    SETTINGS_DESCRIPTION = "Change the rules across all posting windows (admins only): min_gap_minutes (0 to 720), " \
                           "min_gap_scope (account: same account, or workspace) and outside_window_policy (warn: " \
                           "anyone can schedule with a warning; admins_only; block: nobody can)."
    SLOTS_DESCRIPTION = "List open posting slots between two dates (YYYY-MM-DD, at most 62 days apart) for the " \
                        "caller. Give social_account_ids to get the slots those accounts can take."
    NEXT_SLOT_DESCRIPTION = "The first open posting slot from now for the caller, or none. Give social_account_ids " \
                            "for the accounts the post goes to."

    DAYS = %w[mon tue wed thu fri sat sun].freeze
    MAX_DAYS = 62

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    def windows(_input = {})
      gate(:index?) || {
        posting_windows: @workspace.posting_windows.includes(:team).ordered.map { |window| summary(window) },
        settings: ::Posting::Settings.new(@workspace).to_h, time_zone: time_zone
      }
    end

    def create(input)
      return gate(:create?) if gate(:create?)

      attributes, problem = attributes_from(input)
      return failure(problem) if problem

      window = @workspace.posting_windows.build(attributes)
      window.position = @workspace.posting_windows.maximum(:position).to_i + 1
      save(window, "Posting window added")
    end

    def update(input)
      window = @workspace.posting_windows.find_by(id: input[:posting_window_id])
      return gate(:index?) || failure("Posting window not found with ID: #{input[:posting_window_id]}") unless window
      return gate(:update?) if gate(:update?)

      attributes, problem = attributes_from(input)
      return failure(problem) if problem

      window.assign_attributes(attributes)
      save(window, "Posting window saved")
    end

    def update_settings(input)
      return gate(:update_settings?) if gate(:update_settings?)

      settings = ::Posting::Settings.new(@workspace).update!(input.to_h.stringify_keys.slice(*::Posting::Settings::KEYS))
      { success: true, message: "Posting rules saved.", settings: settings }
    rescue ::Posting::Settings::Invalid => e
      failure(e.message)
    end

    def slots(input)
      return gate(:slots?) if gate(:slots?)

      from, to, problem = date_range(input)
      return failure(problem) if problem

      found = service(input).call(from: from, to: to)
      { slots: found.map { |slot| slot_summary(slot) }, total: found.size, time_zone: time_zone }
    end

    def next_slot(input)
      return gate(:slots?) if gate(:slots?)

      slot = service(input).next_slot
      return { slot: nil, message: "There is no open posting slot in the next four weeks." } unless slot

      { slot: slot_summary(slot), time_zone: time_zone }
    end

    private

    def gate(action)
      FeatureGate.new(workspace: @workspace, user: @user).module_refusal(:posting_windows) ||
        (failure(refusal_message(action)) unless PostingWindowPolicy.new(@user, PostingWindow.new(workspace: @workspace)).public_send(action))
    end

    def refusal_message(action)
      return "You need to be a member of this workspace to see its posting windows." if %i[index? slots?].include?(action)

      "Only a workspace admin can change posting windows."
    end

    def save(window, done)
      return failure(window.errors.full_messages.first, errors: window.errors.full_messages) unless window.save

      ::Posting::Telemetry.window_saved(window, user: @user)

      warnings = window.warnings.pluck(:message)
      { success: true, message: [done, *warnings].join(". ").sub(/\.?\z/, "."), posting_window: summary(window.reload) }
    end

    # PostingWindow attributes from the tool's friendlier input, or [nil, problem].
    def attributes_from(input)
      input = input.to_h.symbolize_keys
      attributes = input.slice(:name, :timing_mode, :max_posts, :min_gap_minutes, :platforms)
      %i[start end].each do |edge|
        value = input[:"#{edge}_time"]
        next if value.nil?

        minute = clock(value)
        return [nil, "#{edge}_time must be HH:MM, for example 09:00."] unless minute

        attributes[:"#{edge}_minute"] = minute
      end
      if input.key?(:fixed_times)
        minutes = Array(input[:fixed_times]).map { |value| clock(value) }
        return [nil, "fixed_times must be HH:MM times, for example [\"09:30\", \"11:00\"]."] if minutes.any?(&:nil?)

        attributes[:fixed_times] = minutes
      end
      if input.key?(:days)
        days = Array(input[:days]).map { |day| DAYS.index(day.to_s.downcase[0, 3]) }
        return [nil, "days must be names such as mon, tue or sun."] if days.any?(&:nil?)

        attributes[:days] = days
      end
      team, problem = team_from(input)
      return [nil, problem] if problem

      attributes[:team] = team if input.key?(:team_id)
      attributes[:platforms] = Array(attributes[:platforms]).map { |platform| platform == "x" ? "twitter" : platform } if attributes.key?(:platforms)
      [attributes, nil]
    end

    def team_from(input)
      return [nil, nil] if input[:team_id].blank?

      team = @workspace.teams.find_by(id: input[:team_id])
      team ? [team, nil] : [nil, "Team not found with ID: #{input[:team_id]}"]
    end

    def clock(value)
      match = value.to_s.strip.match(/\A(\d{1,2}):(\d{2})\z/)
      return unless match

      hour = match[1].to_i
      min = match[2].to_i
      (hour * 60) + min if hour.between?(0, 23) && min.between?(0, 59)
    end

    def date_range(input)
      today = Time.current.in_time_zone(@workspace.tz).to_date
      from = input[:from].present? ? Date.iso8601(input[:from].to_s) : today
      to = input[:to].present? ? Date.iso8601(input[:to].to_s) : from + 6
      return [nil, nil, "to must be on or after from."] if to < from
      return [nil, nil, "Ask for at most #{MAX_DAYS} days at a time."] if (to - from).to_i > MAX_DAYS

      [from, to, nil]
    rescue Date::Error
      [nil, nil, "from and to must be dates (YYYY-MM-DD)."]
    end

    def service(input)
      ::Posting::Slots.new(workspace: @workspace, account_ids: input[:social_account_ids], author: @user)
    end

    def summary(window)
      {
        id: window.id, name: window.name, sentence: window.sentence,
        start_time: hhmm(window.start_minute), end_time: hhmm(window.end_minute),
        days: window.days.map { |day| DAYS[day] }, timing_mode: window.timing_mode,
        fixed_times: window.spread? ? nil : window.fixed_times.map { |minute| hhmm(minute) },
        max_posts: window.max_posts, min_gap_minutes: window.min_gap_minutes,
        platforms: window.platforms, team: window.team&.name
      }.compact
    end

    def slot_summary(slot)
      local = slot[:at].in_time_zone(@workspace.tz)
      { at: slot[:at].iso8601, local_time: local.strftime("%a %-d %b at %-I:%M %p"), window: slot[:window_name], window_id: slot[:window_id] }
    end

    def hhmm(minute) = format("%<h>02d:%<m>02d", h: minute / 60, m: minute % 60)

    def time_zone = @workspace.tz.tzinfo.name

    def failure(message, **extra)
      { success: false, error: message, **extra }
    end
  end
end

# frozen_string_literal: true

module PostMetrics
  # X bills every post it returns, so its numbers are read only when a member
  # asks, and each X connection at most once a day.
  module ManualXSync
    EVERY = 1.day

    Result = Data.define(:status, :next_sync_at) do
      def queued? = status == :queued
    end

    # @return [Result] status is :queued, :too_soon, :not_connected or :not_on_plan
    def self.request(workspace)
      return Result.new(status: :not_on_plan, next_sync_at: nil) unless Social::XAccess.allowed?(workspace)

      connections = connections(workspace)
      return Result.new(status: :not_connected, next_sync_at: nil) unless connections.exists?

      # Each claim is one conditional update, so two clicks cannot both win.
      claimed = connections.pluck(:id).select do |id|
        due(Integration.where(id: id)).update_all(last_sync_at: Time.current) == 1
      end
      return Result.new(status: :too_soon, next_sync_at: next_sync_at(workspace)) if claimed.empty?

      PostMetricsSyncJob.perform_later(workspace.id, ["twitter"], claimed)
      Result.new(status: :queued, next_sync_at: next_sync_at(workspace))
    end

    # When a member may next ask, or nil when they may ask now.
    def self.next_sync_at(workspace)
      connections = connections(workspace)
      return nil if due(connections).exists?

      connections.minimum(:last_sync_at)&.+(EVERY)
    end

    def self.connections(workspace)
      workspace.integrations.where(platform: "twitter", status: :active)
    end

    def self.due(scope)
      scope.where("integrations.last_sync_at IS NULL OR integrations.last_sync_at <= ?", EVERY.ago)
    end
    private_class_method :connections, :due
  end
end

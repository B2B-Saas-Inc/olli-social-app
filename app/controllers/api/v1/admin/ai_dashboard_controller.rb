# frozen_string_literal: true

module Api
  module V1
    module Admin
      class AiDashboardController < BaseController
        before_action :require_superadmin!
        skip_before_action :set_current_workspace

        # GET /api/v1/admin/ai_dashboard
        def show
          this_month = AiUsageLog.this_month
          total_input = this_month.sum(:input_tokens)
          total_output = this_month.sum(:output_tokens)
          total_tokens = total_input + total_output
          total_cost = this_month.sum(:cost_cents)
          total_requests = this_month.count

          by_model_rows = ActiveRecord::Base.connection.select_all(
            this_month.group(:model_name).select(
              "model_name",
              "SUM(input_tokens) AS sum_input",
              "SUM(output_tokens) AS sum_output",
              "SUM(cost_cents) AS sum_cost",
              "COUNT(*) AS request_count"
            ).to_sql
          )
          by_model = by_model_rows.map do |row|
            {
              model: row["model_name"],
              tokens: row["sum_input"].to_i + row["sum_output"].to_i,
              cost_cents: row["sum_cost"].to_i,
              requests: row["request_count"].to_i
            }
          end

          by_feature_rows = ActiveRecord::Base.connection.select_all(
            this_month.group(:feature).select(
              "feature",
              "SUM(input_tokens) AS sum_input",
              "SUM(output_tokens) AS sum_output",
              "SUM(cost_cents) AS sum_cost",
              "COUNT(*) AS request_count"
            ).to_sql
          )
          by_feature = by_feature_rows.map do |row|
            {
              feature: row["feature"],
              tokens: row["sum_input"].to_i + row["sum_output"].to_i,
              cost_cents: row["sum_cost"].to_i,
              requests: row["request_count"].to_i
            }
          end

          top_ws_rows = ActiveRecord::Base.connection.select_all(
            this_month
              .joins("INNER JOIN workspaces ON workspaces.id = ai_usage_logs.workspace_id")
              .group("workspaces.id", "workspaces.name")
              .select(
                "workspaces.id AS ws_id",
                "workspaces.name AS ws_name",
                "SUM(input_tokens) AS sum_input",
                "SUM(output_tokens) AS sum_output",
                "SUM(cost_cents) AS sum_cost",
                "COUNT(*) AS request_count"
              )
              .order("sum_cost DESC")
              .limit(10)
              .to_sql
          )
          top_workspaces = top_ws_rows.map do |row|
            {
              workspace_id: row["ws_id"],
              workspace_name: row["ws_name"],
              tokens: row["sum_input"].to_i + row["sum_output"].to_i,
              cost_cents: row["sum_cost"].to_i,
              requests: row["request_count"].to_i
            }
          end

          daily_rows = ActiveRecord::Base.connection.select_all(
            AiUsageLog
              .where("created_at >= ?", 30.days.ago.beginning_of_day)
              .group("DATE(created_at)")
              .select(
                "DATE(created_at) AS date",
                "SUM(input_tokens + output_tokens) AS total_tokens",
                "SUM(cost_cents) AS total_cost",
                "COUNT(*) AS request_count"
              )
              .order("date ASC")
              .to_sql
          )
          daily_trend = daily_rows.map do |row|
            {
              date: row["date"].to_s,
              tokens: row["total_tokens"].to_i,
              cost_cents: row["total_cost"].to_i,
              requests: row["request_count"].to_i
            }
          end

          render json: {
            data: {
              summary: {
                total_tokens_this_month: total_tokens,
                total_cost_cents_this_month: total_cost,
                total_requests_this_month: total_requests,
                avg_tokens_per_request: total_requests > 0 ? (total_tokens.to_f / total_requests).round : 0,
                avg_cost_per_request_cents: total_requests > 0 ? (total_cost.to_f / total_requests).round(2) : 0
              },
              by_model: by_model,
              by_feature: by_feature,
              top_workspaces: top_workspaces,
              daily_trend: daily_trend
            }
          }
        end

        # GET /api/v1/admin/ai_dashboard/workspace_usage?workspace_id=xxx
        def workspace_usage
          workspace = Workspace.find(params[:workspace_id])
          logs = workspace.ai_usage_logs.this_month

          by_feature_rows = ActiveRecord::Base.connection.select_all(
            logs.group(:feature).select(
              "feature",
              "SUM(input_tokens + output_tokens) AS total_tokens",
              "SUM(cost_cents) AS total_cost",
              "COUNT(*) AS request_count"
            ).to_sql
          )
          by_feature = by_feature_rows.map do |row|
            { feature: row["feature"], tokens: row["total_tokens"].to_i, cost_cents: row["total_cost"].to_i, requests: row["request_count"].to_i }
          end

          by_model_rows = ActiveRecord::Base.connection.select_all(
            logs.group(:model_name).select(
              "model_name",
              "SUM(input_tokens + output_tokens) AS total_tokens",
              "SUM(cost_cents) AS total_cost",
              "COUNT(*) AS request_count"
            ).to_sql
          )
          by_model = by_model_rows.map do |row|
            { model: row["model_name"], tokens: row["total_tokens"].to_i, cost_cents: row["total_cost"].to_i, requests: row["request_count"].to_i }
          end

          by_user_rows = ActiveRecord::Base.connection.select_all(
            logs.joins(:user).group("users.id", "users.email", "users.display_name").select(
              "users.id AS user_id",
              "users.email AS user_email",
              "users.display_name AS user_name",
              "SUM(input_tokens + output_tokens) AS total_tokens",
              "SUM(cost_cents) AS total_cost",
              "COUNT(*) AS request_count"
            ).order("total_cost DESC").limit(20).to_sql
          )
          by_user = by_user_rows.map do |row|
            {
              user_id: row["user_id"],
              user_email: row["user_email"],
              user_name: row["user_name"],
              tokens: row["total_tokens"].to_i,
              cost_cents: row["total_cost"].to_i,
              requests: row["request_count"].to_i
            }
          end

          recent_logs = logs.includes(:user).order(created_at: :desc).limit(50).map do |log|
            {
              id: log.id,
              feature: log.feature,
              model_name: log.model_name,
              input_tokens: log.input_tokens,
              output_tokens: log.output_tokens,
              cost_cents: log.cost_cents,
              user_email: log.user&.email,
              created_at: log.created_at
            }
          end

          render json: {
            data: {
              workspace_id: workspace.id,
              workspace_name: workspace.name,
              summary: {
                total_tokens: logs.sum(:input_tokens) + logs.sum(:output_tokens),
                total_cost_cents: logs.sum(:cost_cents),
                total_requests: logs.count
              },
              by_feature: by_feature,
              by_model: by_model,
              by_user: by_user,
              recent_logs: recent_logs
            }
          }
        end
      end
    end
  end
end


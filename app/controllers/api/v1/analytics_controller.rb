module Api
module V1
class AnalyticsController < BaseController
# GET /api/v1/workspaces/:workspace_id/analytics
def index
period = params[:period] || "current_month"
start_date, end_date = resolve_period(period)

    analytics = {  
      workspace: {  
        id: current_workspace.id,  
        name: current_workspace.name,  
        active_members: current_workspace.workspace_memberships.active_members.count,  
        total_members: current_workspace.workspace_memberships.count  
      },  
      campaigns: {  
        total: current_workspace.campaigns.count,  
        active: current_workspace.campaigns.active_campaigns.count,  
        completed: current_workspace.campaigns.where(status: :completed).count,  
        created_in_period: current_workspace.campaigns  
                                            .where(created_at: start_date..end_date)  
                                            .count  
      },  
      content: {  
        drafts_created: current_workspace.drafts  
                                         .where(created_at: start_date..end_date)  
                                         .count,  
        events_scheduled: current_workspace.calendar_events  
                                           .where(created_at: start_date..end_date)  
                                           .count,  
        events_published: current_workspace.calendar_events  
                                           .where(status: :published, created_at: start_date..end_date)  
                                           .count,  
        events_failed: current_workspace.calendar_events  
                                        .where(status: :failed, created_at: start_date..end_date)  
                                        .count  
      },  
      assets: {  
        total: current_workspace.assets.count,  
        uploaded_in_period: current_workspace.assets  
                                             .where(created_at: start_date..end_date)  
                                             .count,  
        by_type: current_workspace.assets.group(:asset_type).count  
      },  
      amplification: {  
        posts: current_workspace.amplification_posts  
                                .where(created_at: start_date..end_date)  
                                .count,  
        total_participants: AmplificationParticipant  
                              .joins(:amplification_post)  
                              .where(amplification_posts: { workspace_id: current_workspace.id })  
                              .where(created_at: start_date..end_date)  
                              .count  
      },  
      ai_usage: {  
        total_requests: current_workspace.ai_usage_logs  
                                         .where(created_at: start_date..end_date)  
                                         .count,  
        total_tokens: current_workspace.ai_usage_logs  
                                       .where(created_at: start_date..end_date)  
                                       .sum("input_tokens + output_tokens"),  
        total_cost_cents: current_workspace.ai_usage_logs  
                                           .where(created_at: start_date..end_date)  
                                           .sum(:cost_cents)  
      }  
    }

    render json: {  
      data: analytics,  
      meta: {  
        period: period,  
        start_date: start_date,  
        end_date: end_date,  
        generated_at: Time.current  
      }  
    }  
  end

  private

  def resolve_period(period)  
    case period  
    when "current_month"  
      [Time.current.beginning_of_month, Time.current.end_of_month]  
    when "last_month"  
      last_month = 1.month.ago  
      [last_month.beginning_of_month, last_month.end_of_month]  
    when "last_7_days"  
      [7.days.ago.beginning_of_day, Time.current]  
    when "last_30_days"  
      [30.days.ago.beginning_of_day, Time.current]  
    when "last_90_days"  
      [90.days.ago.beginning_of_day, Time.current]  
    when "all_time"  
      [Time.new(2020, 1, 1), Time.current]  
    else  
      [Time.current.beginning_of_month, Time.current.end_of_month]  
    end  
  end  
end  
end
end


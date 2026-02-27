module Api
module V1
class LeaderboardController < BaseController
# GET /api/v1/workspaces/:workspace_id/leaderboard
def index
period = params[:period] || "current_month"
start_date, end_date = resolve_period(period)

    # Calculate engagement scores from various activities  
    members = current_workspace.workspace_memberships  
                               .active_members  
                               .includes(:user)

    leaderboard = members.map do |membership|  
      user = membership.user

      # Count activities in the period  
      drafts_count = current_workspace.drafts  
                                      .where(user: user, created_at: start_date..end_date)  
                                      .count

      events_count = current_workspace.calendar_events  
                                      .where(user: user, status: :published, created_at: start_date..end_date)  
                                      .count

      amplifications_count = AmplificationParticipant  
                               .joins(:amplification_post)  
                               .where(user: user, amplification_posts: { workspace_id: current_workspace.id })  
                               .where(created_at: start_date..end_date)  
                               .count

      score = (drafts_count * 1) + (events_count * 3) + (amplifications_count * 2)

      {  
        user_id: user.id,  
        display_name: user.full_name,  
        photo_url: user.photo_url,  
        role: membership.role,  
        score: score,  
        drafts_count: drafts_count,  
        published_count: events_count,  
        amplifications_count: amplifications_count  
      }  
    end

    leaderboard.sort_by! { |entry| -entry[:score] }

    # Add rank  
    leaderboard.each_with_index { |entry, i| entry[:rank] = i + 1 }

    render json: {  
      data: leaderboard,  
      meta: {  
        period: period,  
        start_date: start_date,  
        end_date: end_date  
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
    when "current_week"  
      [Time.current.beginning_of_week, Time.current.end_of_week]  
    when "all_time"  
      [Time.new(2020, 1, 1), Time.current]  
    else  
      [Time.current.beginning_of_month, Time.current.end_of_month]  
    end  
  end  
end  
end
end


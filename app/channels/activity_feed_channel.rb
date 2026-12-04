# frozen_string_literal: true

class ActivityFeedChannel < ApplicationCable::Channel
  def subscribed
    workspace = current_user.workspaces.find_by(id: params[:workspace_id])
    return reject unless workspace && current_user.may_act_in?(workspace)

    stream_from "activity_feed_#{workspace.id}"
  end

  def unsubscribed
    stop_all_streams
  end
end

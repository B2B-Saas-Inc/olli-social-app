# frozen_string_literal: true

module Api
  module V1
    # Where a shared preview lives in the app, for a signed-in teammate. Anyone
    # else is told there is nothing there, as they would be for an unknown link.
    class PostPreviewResolutionsController < ApplicationController
      skip_after_action :verify_authorized, raise: false
      skip_after_action :verify_policy_scoped, raise: false

      # GET /v1/post_previews/:token/resolve
      def show
        link = PostPreviewLink.open(params[:token])
        return render_not_found unless link && current_user.member_of?(link.workspace)

        render json: { data: { workspace_id: link.workspace_id, calendar_event_id: link.calendar_event_id } }
      end
    end
  end
end

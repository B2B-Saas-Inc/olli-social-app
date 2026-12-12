# frozen_string_literal: true

module Api
  module V1
    # A post's preview for anyone holding its link. No sign-in: the token is the
    # only key, and the answer holds the post and nothing else of the workspace.
    # Throttled per visitor in config/initializers/rack_attack.rb.
    class PublicPostPreviewsController < ApplicationController
      skip_before_action :authenticate_user!
      skip_after_action :verify_authorized, raise: false
      skip_after_action :verify_policy_scoped, raise: false

      # GET /v1/public/post_previews/:token
      def show
        response.headers["Cache-Control"] = "no-store"
        link = PostPreviewLink.open(params[:token])
        return render json: { error: "not_found" }, status: :not_found unless link

        link.record_view!
        render json: { data: ::PostPreviews::Presenter.new(link.calendar_event).as_json }
      end

      private

      # Every miss answers alike, with no word about the workspace.
      def not_found(_exception = nil)
        response.headers["Cache-Control"] = "no-store"
        render json: { error: "not_found" }, status: :not_found
      end
    end
  end
end

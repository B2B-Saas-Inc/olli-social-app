# frozen_string_literal: true

# NOTE: This is a consolidated version with PostHog wiring.
# The full controller is provided in Bundle 1; PostHog tracking
# is already included in that version. This file is provided for
# completeness in the PostHog wiring bundle.

module Api
  module V1
    class AmplificationPostsController < BaseController
      require_module :amplify

      before_action :set_post, only: %i[show destroy]

      # Index uses `authorize` with a new record instead of `policy_scope`;
      # skip Pundit's scope verification to prevent PolicyScopingNotPerformedError.
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/amplification_posts
      def index
        authorize AmplificationPost.new(workspace: current_workspace)

        posts = current_workspace.amplification_posts
                                 .includes(:submitted_by, :amplification_actions, amplification_participants: :user)
                                 .recent

        posts = posts.by_platform(params[:platform]) if params[:platform].present?
        posts = posts.submitted_by_user(params[:user_id]) if params[:user_id].present?
        posts = filter_for_current_user(posts)

        render_paginated(posts, AmplificationPostSerializer,
                         params: { current_user: current_user,
                                   accounts: Amplification::Options.accounts_for(current_user, current_workspace) })
      end

      # GET /api/v1/workspaces/:workspace_id/amplification_posts/:id
      def show
        authorize @post

        participants = @post.amplification_participants.includes(:user).order(created_at: :desc)

        participant_data = participants.map do |ap|
          {
            id: ap.id,
            user_id: ap.user.id,
            display_name: ap.user.display_name || ap.user.full_name,
            photo_url: ap.user.photo_url,
            participated_at: ap.created_at,
            verification: AmplificationPostSerializer.verification(@post.amplification_actions.select { |a| a.user_id == ap.user_id })
          }
        end

        post_data = AmplificationPostSerializer.new(
          @post,
          params: { current_user: current_user }
        ).serializable_hash[:data]

        render json: {
          data: post_data,
          included: {
            participants: participant_data
          }
        }
      end

      # POST /api/v1/workspaces/:workspace_id/amplification_posts
      def create
        authorize AmplificationPost.new(workspace: current_workspace)

        service = AmplificationService.new(current_user, current_workspace)
        result = service.submit_for_amplification(post_params)

        if result[:success]
          PosthogService.capture(
            distinct_id: current_user.id,
            event: "amplification_submitted",
            properties: {
              workspace_id: current_workspace.id,
              platform: result[:post].platform,
              amplification_post_id: result[:post].id
            }
          )

          render_resource(result[:post], AmplificationPostSerializer,
                          status: :created,
                          params: { current_user: current_user })
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: result[:error],
              details: result[:details] || []
            }
          }, status: :unprocessable_content
        end
      end

      # GET /api/v1/workspaces/:workspace_id/amplification_posts/preview?url=...
      def preview
        authorize AmplificationPost.new(workspace: current_workspace), :create?

        url = params[:url].to_s.strip
        return render_preview_error("URL is required") if url.blank?

        begin
          uri = URI.parse(url)
          return render_preview_error("Invalid URL") unless uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)
        rescue URI::InvalidURIError
          return render_preview_error("Invalid URL")
        end

        response = Faraday.get(url) do |req|
          req.options.timeout = 5
          req.options.open_timeout = 5
          req.headers["User-Agent"] = "OlliBot/1.0"
          req.headers["Accept"] = "text/html"
        end

        doc = Nokogiri::HTML(response.body)

        render json: {
          title: og_content(doc, "og:title") || doc.at_css("title")&.text&.strip,
          description: og_content(doc, "og:description") || og_content(doc, "description"),
          image_url: og_content(doc, "og:image"),
          url: og_content(doc, "og:url") || url
        }
      rescue Faraday::Error => e
        render_preview_error("Could not fetch URL: #{e.message}")
      end

      # DELETE /api/v1/workspaces/:workspace_id/amplification_posts/:id
      def destroy
        authorize @post
        @post.destroy!
        render json: { message: "Amplification post deleted successfully." }, status: :ok
      end

      private

      def set_post
        @post = current_workspace.amplification_posts.find(params[:id])
      end

      # ?filter=mine|joined, the page's tabs. Anything else lists every post.
      def filter_for_current_user(posts)
        case params[:filter]
        when "mine" then posts.submitted_by_user(current_user.id)
        when "joined"
          # A subquery: joining here as well as preloading the participants would
          # load only the caller's row for each post.
          posts.where(id: AmplificationPost.participated_by(current_user.id).select(:id))
        else posts
        end
      end

      def post_params
        params.require(:amplification_post).permit(
          :original_post_id, :platform, :content_preview, :target_audience, :post_url
        )
      end

      def og_content(doc, property)
        node = doc.at_css("meta[property='#{property}']") || doc.at_css("meta[name='#{property}']")
        node&.[]("content")&.strip.presence
      end

      def render_preview_error(message)
        render json: { error: { code: "unprocessable_entity", message: message } },
               status: :unprocessable_content
      end
    end
  end
end

# frozen_string_literal: true

# One-click amplification: the signed-in member likes, comments on or reposts a
# colleague's post through their own connected account, or reports a share
# they made by hand. Nothing here acts for anyone but the member asking.
module Api
  module V1
    class AmplificationActionsController < BaseController
      require_module :amplify

      before_action :set_post
      skip_after_action :verify_policy_scoped

      # POST /v1/workspaces/:workspace_id/amplification_posts/:amplification_post_id/actions
      # { platform, kind: like|comment|repost, body? }
      def create
        authorize @post, :show?, policy_class: AmplificationPostPolicy
        action = Amplification::Request.new(current_user, @post).act(platform: params.require(:platform), kind: params.require(:kind),
                                                                     body: params[:body])
        track("amplification_action_requested", action)
        render json: { data: AmplificationActionSerializer.call(action) }, status: :accepted
      rescue Amplification::Request::Refused => e
        render_error(e.message, code: "unprocessable_entity", status: :unprocessable_content)
      end

      # POST .../actions/self_report { platform }
      def self_report
        authorize @post, :show?, policy_class: AmplificationPostPolicy
        action = Amplification::Request.new(current_user, @post).self_report(platform: params.require(:platform))
        track("amplification_self_reported", action)
        render json: { data: AmplificationActionSerializer.call(action) }, status: :created
      rescue Amplification::Request::Refused => e
        render_error(e.message, code: "unprocessable_entity", status: :unprocessable_content)
      end

      # POST .../actions/suggest_comment { platform }
      # A comment for the member to edit; nothing is sent.
      def suggest_comment
        authorize @post, :show?, policy_class: AmplificationPostPolicy
        platform = params[:platform].presence || @post.platform
        text = [@post.content_preview, @post.post_url].compact_blank.join("\n\n")
        return render_error("There is no post text to comment on.", code: "unprocessable_entity", status: :unprocessable_content) if text.blank?

        result = ::Ai::ContentGenerationService.new.suggest_comment(post_text: text, platform: platform,
                                                                    workspace: current_workspace, user: current_user)
        render json: { data: { content: result[:content] } }
      rescue ::Ai::BaseService::QuotaExceededError, ::Ai::BaseService::RateLimitError => e
        render_error(e.message, code: "rate_limited", status: :too_many_requests)
      rescue ::Ai::BaseService::ProviderError, Faraday::Error
        render_error("The AI service is unavailable. Write your own comment or try again.", code: "service_unavailable",
                                                                                            status: :service_unavailable)
      end

      private

      def set_post
        @post = current_workspace.amplification_posts.find(params[:amplification_post_id])
      end

      def track(event, action)
        PosthogService.capture(distinct_id: current_user.id, event: event,
                               properties: { workspace_id: current_workspace.id, amplification_post_id: @post.id,
                                             platform: action.platform, kind: action.kind })
      end
    end
  end
end

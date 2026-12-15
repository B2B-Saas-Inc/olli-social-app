# frozen_string_literal: true

module Api
  module V1
    class NewsletterDestinationsController < BaseController
      before_action -> { forbidden unless @newsletter_key }

      def show
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        render json: { workspace: { id: current_workspace.id, name: current_workspace.name },
                       accounts: newsletter_accounts.map { |page| { id: page.id, name: page.name } } }
      end

      private

      def workspace_identifier
        @newsletter_key&.newsletter_workspace_id
      end
    end
  end
end

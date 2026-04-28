# frozen_string_literal: true

module Ai
  module AvatarTools
    # Checks onboarding progress for the workspace.
    class GetOnboardingStatus < BaseTool
      def self.definition
        {
          name: "get_onboarding_status",
          description: "Check onboarding progress for the workspace. Shows which setup steps are " \
                       "completed and what remains (connect LinkedIn, add team members, etc.).",
          parameters: { type: "object", properties: {} }
        }
      end

      # Return onboarding completion status and checklist items.
      #
      # @param input [Hash] (unused)
      # @return [Hash] :completed, :progress_percentage, :checklist
      def call(_input)
        onboarding = workspace.onboarding
        checklist = workspace.checklist_items

        {
          completed: onboarding&.completed?,
          progress_percentage: onboarding&.progress_percentage || 0,
          checklist: checklist.map { |item|
            { name: item.name, description: item.description,
              completed: item.completed?, completed_at: item.completed_at }
          }
        }
      end
    end
  end
end

# frozen_string_literal: true

module Ai
  # The company's and the writer's standing instructions for generated copy,
  # and the words the company never wants used.
  module WritingInstructions
    module_function

    def for(workspace, user)
      parts = []
      company = workspace.settings&.dig("ai_instructions").presence
      personal = user.ai_instructions.presence
      block_list = workspace.settings&.dig("brand_block_list")

      parts << "Company instructions (follow these with highest priority): #{company}" if company
      parts << "User instructions: #{personal}" if personal
      parts << "BLOCKED WORDS/PHRASES (never use these in generated content): #{block_list.join(", ")}" if block_list.present?

      parts.any? ? parts.join("\n") : ""
    end
  end
end

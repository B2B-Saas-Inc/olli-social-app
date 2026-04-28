# frozen_string_literal: true

module Ai
  module AvatarTools
    # Creates a new Ideal Customer Profile.
    class CreateIcp < BaseTool
      def self.definition
        {
          name: "create_icp",
          description: "Create a new Ideal Customer Profile (ICP).",
          parameters: { type: "object", properties: {
            name: { type: "string", description: "ICP name (required)" },
            description: { type: "string", description: "Detailed description of this ICP" },
            job_titles: { type: "string", description: "Target job titles" },
            company_size: { type: "string", description: "Target company size range" },
            seniority_level: { type: "string", description: "Target seniority level" },
            department: { type: "string", description: "Target department" },
            pain_points: { type: "string", description: "Key pain points of this ICP" },
            goals: { type: "string", description: "Goals of this ICP" }
          }, required: ["name"] }
        }
      end

      def call(input)
        icp = workspace.icps.new(
          name: input["name"], description: input["description"], job_titles: input["job_titles"],
          company_size: input["company_size"], seniority_level: input["seniority_level"],
          department: input["department"], pain_points: input["pain_points"],
          goals: input["goals"], created_by_id: user.id
        )
        if icp.save
          { success: true, icp: { id: icp.id, name: icp.name } }
        else
          { success: false, errors: icp.errors.full_messages }
        end
      end
    end
  end
end

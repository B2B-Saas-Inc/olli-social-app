# frozen_string_literal: true

module Ai
  module AvatarTools
    # Lists uploaded assets (images, documents, etc.).
    class GetAssets < BaseTool
      def self.definition
        {
          name: "get_assets",
          description: "List uploaded assets (images, documents, etc.) in the workspace.",
          parameters: { type: "object", properties: {
            type: { type: "string", description: "Filter by asset type (e.g. image, document, video)" },
            limit: { type: "integer", description: "Max results (default: 20)" }
          } }
        }
      end

      def call(input)
        assets = workspace.assets
        assets = assets.where(asset_type: input["type"]) if input["type"].present?
        assets = assets.limit(input["limit"] || 20).order(created_at: :desc)
        {
          assets: assets.map { |a|
            { id: a.id, filename: a.filename, asset_type: a.asset_type, file_size: a.file_size,
              uploaded_by: a.uploader&.display_name || a.uploader&.email, created_at: a.created_at }
          },
          total: assets.count
        }
      end
    end
  end
end

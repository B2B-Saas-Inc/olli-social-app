# frozen_string_literal: true

module Api
  module V1
    # The sizes of one video: merging others in, splitting one out, and
    # choosing which one the Library lists.
    class AssetRenditionsController < BaseController
      before_action :set_main

      # POST /v1/workspaces/:workspace_id/assets/:asset_id/renditions
      # { asset_ids: [...] }
      def create
        ids = Array(params.require(:asset_ids)).grep(String).uniq
        others = current_workspace.assets.where(id: ids).to_a
        return render_error("Some of those videos were not found.", status: :not_found, code: "not_found") if others.size != ids.size

        others.each { |other| authorize other, :update? }
        group.merge(others)
        render_group(@main)
      end

      # PATCH /v1/workspaces/:workspace_id/assets/:asset_id/renditions/:id
      # { main: true }
      def update
        render_group(group.make_main(size))
      end

      # DELETE /v1/workspaces/:workspace_id/assets/:asset_id/renditions/:id
      def destroy
        group.split(size)
        render_group(@main)
      end

      private

      def set_main
        @main = current_workspace.assets.find(params[:asset_id])
        authorize @main, :update?
      end

      def size
        current_workspace.assets.find(params[:id])
      end

      def group
        Assets::SizeGroup.new(@main)
      end

      def render_group(main)
        render_resource(main.reload, AssetSerializer)
      end

      rescue_from Assets::SizeGroup::Refused do |error|
        render_error(error.message, code: "unprocessable_entity")
      end
    end
  end
end

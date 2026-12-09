# frozen_string_literal: true

module Api
  module V1
    # The links, headings and profile icons on the workspace's Link in bio page.
    class BioItemsController < BaseController
      require_module :link_in_bio

      before_action :set_page
      before_action :set_item, only: %i[update destroy]

      # POST /v1/workspaces/:workspace_id/bio_page/items
      def create
        item = @page.items.build(item_params.merge(workspace_id: current_workspace.id, position: next_position))
        authorize @page, :update?
        return unless within_limit?(item) && schedule_allowed?(item)

        item.save!
        forget_caches
        render json: { data: ::BioPages::Presenter.new(@page.reload, admin: true).as_json }, status: :created
      end

      # PATCH /v1/workspaces/:workspace_id/bio_page/items/:id
      def update
        authorize @page, :update?
        @item.assign_attributes(item_params)
        return unless schedule_allowed?(@item)

        @item.save!
        forget_caches
        render json: { data: ::BioPages::Presenter.new(@page.reload, admin: true).as_json }
      end

      # DELETE /v1/workspaces/:workspace_id/bio_page/items/:id
      def destroy
        authorize @page, :update?
        @item.destroy!
        forget_caches
        render json: { data: ::BioPages::Presenter.new(@page.reload, admin: true).as_json }
      end

      # POST /v1/workspaces/:workspace_id/bio_page/items/reorder { ids: [...] }
      def reorder
        authorize @page, :update?
        ids = Array(params[:ids]).map(&:to_s)
        known = @page.items.pluck(:id)
        return render_error("Send every item once.", code: "INVALID_ORDER") unless ids.sort == known.sort

        BioItem.transaction { ids.each_with_index { |id, index| @page.items.where(id: id).update_all(position: index, updated_at: Time.current) } }
        forget_caches
        render json: { data: ::BioPages::Presenter.new(@page.reload, admin: true).as_json }
      end

      private

      def set_page
        @page = current_workspace.bio_pages.where(workspace_membership_id: nil).first
        return if @page

        authorize BioPage.new(workspace: current_workspace), :show?
        render_error("Make your page first.", status: :not_found, code: "NO_PAGE")
      end

      def set_item
        @item = @page.items.find(params[:id])
      end

      def item_params
        permitted = params.permit(:kind, :title, :url, :network, :enabled, :highlighted, :starts_at, :ends_at,
                                  :thumbnail_asset_id).to_h.symbolize_keys
        permitted.delete(:kind) if action_name == "update"
        if permitted.key?(:thumbnail_asset_id)
          permitted[:thumbnail_asset_id] =
            current_workspace.assets.where(id: permitted[:thumbnail_asset_id]).first&.id
        end
        permitted
      end

      def next_position
        (@page.items.maximum(:position) || -1) + 1
      end

      # Headings do not count: the limit is on things a visitor can click.
      def within_limit?(item)
        limit = ::BioPages::Access.link_limit(current_workspace)
        return true if limit.nil? || item.kind_header? || @page.items.links.count < limit

        render json: { error: { code: "plan_limit", message: format(::BioPages::Access::LIMIT_MESSAGE, limit: limit),
                                details: { feature: "max_bio_links", upgrade_url: "/billing" } } }, status: :payment_required
        false
      end

      def schedule_allowed?(item)
        return true unless item.scheduled? && (item.will_save_change_to_starts_at? || item.will_save_change_to_ends_at?)
        return true if ::BioPages::Access.scheduling?(current_workspace)

        render json: { error: { code: "plan_limit", message: ::BioPages::Access::SCHEDULING_MESSAGE,
                                details: { feature: "bio_scheduling", upgrade_url: "/billing" } } }, status: :payment_required
        false
      end

      def forget_caches
        PublicBioPagesController.forget_all
        ShortLinkRedirectsController.forget_all
      end
    end
  end
end

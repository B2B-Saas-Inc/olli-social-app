# frozen_string_literal: true

# Open posting slots (spec 8.6, 12.3). author_id defaults to the caller; only
# admins may ask on behalf of someone else.
module Api
  module V1
    class PostingSlotsController < BaseController
      require_module :posting_windows

      skip_after_action :verify_policy_scoped

      MAX_DAYS = 62

      # GET /v1/workspaces/:workspace_id/posting_slots?from=&to=&social_account_ids[]=&author_id=
      def index
        authorize PostingWindow.new(workspace: current_workspace), :slots?
        today = Time.current.in_time_zone(current_workspace.tz).to_date
        from = date_param(:from) || today
        to = date_param(:to) || (from + 6)
        return render_error("to must be on or after from.") if to < from
        return render_error("Ask for at most #{MAX_DAYS} days at a time.") if (to - from).to_i > MAX_DAYS

        slots = service&.call(from: from, to: to)
        return if performed?

        render json: { data: slots.map { |slot| serialize(slot) }, meta: { time_zone: current_workspace.tz.tzinfo.name } }
      end

      # GET /v1/workspaces/:workspace_id/posting_slots/next?social_account_ids[]=
      def next
        authorize PostingWindow.new(workspace: current_workspace), :slots?
        slot = service&.next_slot
        return if performed?

        render json: { data: slot && serialize(slot), meta: { time_zone: current_workspace.tz.tzinfo.name } }
      end

      private

      def service
        author = author_param
        return unless author

        ::Posting::Slots.new(workspace: current_workspace, account_ids: params[:social_account_ids], author: author)
      end

      def author_param
        return current_user if params[:author_id].blank? || params[:author_id] == current_user.id
        return forbidden_author unless policy(PostingWindow.new(workspace: current_workspace)).update?

        current_workspace.members.find_by(id: params[:author_id]) || render_error("That person is not in this workspace.", status: :not_found)
      end

      def forbidden_author
        render_error("Only an admin can see another person's slots.", status: :forbidden)
        nil
      end

      def date_param(key)
        return if params[key].blank?

        Date.iso8601(params[key].to_s)
      rescue Date::Error
        render_error("#{key} must be a date (YYYY-MM-DD).")
        nil
      end

      def serialize(slot)
        { at: slot[:at].iso8601, window_id: slot[:window_id], window_name: slot[:window_name] }
      end
    end
  end
end

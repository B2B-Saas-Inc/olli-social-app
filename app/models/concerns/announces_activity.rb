# frozen_string_literal: true

# Tells open apps about writes to a model, so their lists refresh.
# update_all, delete_all and update_columns skip callbacks: code that uses them
# on one of these tables calls BroadcastService.announce_activity itself.
module AnnouncesActivity
  extend ActiveSupport::Concern

  class_methods do
    def announces_activity(created: nil, updated: nil, destroyed: nil)
      after_create { announce_activity(created) } if created
      # A save that changed nothing, as a repeated import does, is not news.
      after_update { announce_activity(updated) if saved_changes? } if updated
      after_destroy { announce_activity(destroyed) } if destroyed
    end
  end

  private

  def announce_activity(event_type)
    BroadcastService.announce_activity(workspace_id: workspace_id, event_type: event_type, id: id)
  end
end

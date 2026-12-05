# frozen_string_literal: true

# A row that links a campaign with a record, which has to belong to the
# campaign's own workspace.
module CampaignLinkInWorkspace
  extend ActiveSupport::Concern

  class_methods do
    def links_campaign_with(name)
      belongs_to :campaign
      belongs_to name

      validate -> { linked_record_must_be_in_workspace(name) },
               if: -> { changes_to_save.keys.intersect?(["campaign_id", "#{name}_id"]) }
    end
  end

  private

  # A missing record is already refused by belongs_to.
  def linked_record_must_be_in_workspace(name)
    record = public_send(name)
    return unless record && campaign
    return if record.workspace_id == campaign.workspace_id

    errors.add(name, "was not found in this workspace")
  end
end

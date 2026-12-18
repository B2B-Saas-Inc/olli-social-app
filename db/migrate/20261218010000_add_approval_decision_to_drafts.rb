# frozen_string_literal: true

# Who approved or rejected a draft waiting for approval, when, and the note a
# rejection left. A rejected draft stays in Drafts for its author to edit.
class AddApprovalDecisionToDrafts < ActiveRecord::Migration[8.1]
  def change
    unless column_exists?(:drafts, :approved_by_id)
      add_reference :drafts, :approved_by, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }
    end
    add_column :drafts, :approval_decided_at, :datetime unless column_exists?(:drafts, :approval_decided_at)
    add_column :drafts, :approval_note, :text unless column_exists?(:drafts, :approval_note)
    return if index_exists?(:drafts, %i[workspace_id approval_state], name: "index_drafts_waiting_for_approval")

    add_index :drafts, %i[workspace_id approval_state], where: "approval_state = 'waiting'", name: "index_drafts_waiting_for_approval"
  end
end

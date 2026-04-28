# frozen_string_literal: true

module WorkspaceScoped
extend ActiveSupport::Concern

included do
belongs_to :workspace

scope :for_workspace, ->(workspace_id) { where(workspace_id: workspace_id) }

validates :workspace_id, presence: true  
end
end


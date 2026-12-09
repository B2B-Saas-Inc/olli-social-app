# frozen_string_literal: true

# One image made from a Studio template, kept so it can be reopened with the
# same values. The image itself is an ordinary Library asset.
class StudioRender < ApplicationRecord
  belongs_to :studio_template
  belongs_to :asset
  belongs_to :created_by, class_name: "User", optional: true

  validate :asset_in_template_workspace

  private

  def asset_in_template_workspace
    return if asset.nil? || studio_template.nil? || asset.workspace_id == studio_template.workspace_id

    errors.add(:asset, "belongs to another workspace")
  end
end

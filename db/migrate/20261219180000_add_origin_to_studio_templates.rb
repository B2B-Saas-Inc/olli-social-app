# How a Studio template was started (a screenshot, a description, a blank
# canvas, a Figma frame, or the agents for one post), the description it was
# designed from, and where its source lives (a Figma file and frame).
class AddOriginToStudioTemplates < ActiveRecord::Migration[8.1]
  def up
    add_column :studio_templates, :origin, :string, null: false, default: "screenshot" unless column_exists?(:studio_templates, :origin)
    add_column :studio_templates, :prompt, :text unless column_exists?(:studio_templates, :prompt)
    add_column :studio_templates, :source_ref, :jsonb, null: false, default: {} unless column_exists?(:studio_templates, :source_ref)
    return if index_exists?(:studio_templates, %i[workspace_id origin])

    add_index :studio_templates, %i[workspace_id origin]
  end

  def down
    remove_index :studio_templates, %i[workspace_id origin] if index_exists?(:studio_templates, %i[workspace_id origin])
    %i[source_ref prompt origin].each do |column|
      remove_column :studio_templates, column if column_exists?(:studio_templates, column)
    end
  end
end

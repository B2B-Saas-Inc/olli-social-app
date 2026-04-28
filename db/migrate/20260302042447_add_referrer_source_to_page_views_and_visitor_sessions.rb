# frozen_string_literal: true

class AddReferrerSourceToPageViewsAndVisitorSessions < ActiveRecord::Migration[8.1]
  def change
    add_column :page_views, :referrer_source, :string
    add_index  :page_views, [:workspace_id, :referrer_source]

    add_column :visitor_sessions, :referrer_source, :string
    add_index  :visitor_sessions, [:workspace_id, :referrer_source]
  end
end

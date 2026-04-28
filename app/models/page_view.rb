# frozen_string_literal: true

class PageView < ApplicationRecord
include WorkspaceScoped

# Validations
validates :pixel_id, presence: true
validates :visitor_id, presence: true
validates :url, presence: true

# Scopes
scope :by_pixel, ->(pixel_id) { where(pixel_id: pixel_id) }
scope :by_visitor, ->(visitor_id) { where(visitor_id: visitor_id) }
scope :recent, -> { order(created_at: :desc) }
scope :today, -> { where("created_at >= ?", Time.current.beginning_of_day) }
scope :this_week, -> { where("created_at >= ?", 1.week.ago) }
end


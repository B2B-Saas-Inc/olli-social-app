# frozen_string_literal: true

# Post performance numbers from the networks Olli publishes to. See
# PostMetrics::Sync for how they are read and CalendarEvent::METRICS_SQL for
# where they are kept.
module PostMetrics
  # What a network may report. impressions are X's own count; views are what
  # YouTube, Facebook, Instagram and Threads count instead. Bluesky reports
  # neither.
  KEYS = %w[impressions views likes comments shares].freeze
end

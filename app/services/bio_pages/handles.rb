# frozen_string_literal: true

module BioPages
  # The name in a page's address, bio.ollisocial.com/<handle>. Letters, digits, - and _,
  # 3 to 30 characters, starting and ending with a letter or digit. No dots, so a
  # handle can never look like a file (/favicon.ico) or a path (/.well-known).
  module Handles
    FORMAT = /\A[a-z0-9][a-z0-9_-]{1,28}[a-z0-9]\z/
    HOLD_AFTER_CHANGE = 30.days
    RESERVED_FILE = Rails.root.join("config/bio/reserved_handles.yml")

    def self.normalize(value)
      value.to_s.strip.downcase.delete_prefix("@").first(60)
    end

    def self.reserved
      @reserved ||= begin
        data = YAML.safe_load_file(RESERVED_FILE)
        { words: %w[paths brand networks].flat_map { |key| Array(data[key]) }.to_set,
          prefixes: Array(data["prefixes"]), blocked: Array(data["blocked"]) }.freeze
      end
    end

    def self.reload!
      @reserved = nil
    end

    # A short reason the handle can't be used, or nil. page is the page that
    # would hold it, so its own handle is not "taken".
    def self.problem(value, page: nil)
      handle = normalize(value)
      return "Choose a handle of 3 to 30 characters." if handle.length < 3 || handle.length > 30
      return "Use only letters, numbers, - and _, starting and ending with a letter or number." unless handle.match?(FORMAT)
      return "That handle is reserved." if reserved?(handle)
      return "That handle is taken." if taken?(handle, page)

      nil
    end

    def self.reserved?(handle)
      list = reserved
      list[:words].include?(handle) || list[:prefixes].any? { |prefix| handle.start_with?(prefix) } ||
        list[:blocked].any? { |word| handle.include?(word) }
    end

    # Taken by another page, or held for the page that gave it up recently.
    def self.taken?(handle, page)
      others = BioPage.where.not(id: page&.id)
      others.exists?(handle: handle) ||
        others.where(previous_handle: handle).exists?(["handle_changed_at > ?", HOLD_AFTER_CHANGE.ago])
    end
  end
end

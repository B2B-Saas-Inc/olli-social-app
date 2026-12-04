# frozen_string_literal: true

require "csv"

# The CSV that industries and ICPs are imported from: columns name, description,
# key and value, with one row for each criterion.
module CriteriaCsvImport
  extend ActiveSupport::Concern

  private

  # Yields name, description and criteria once for each name in the file, for the
  # caller to create a record from. Returns the number created and the failures.
  # Raises CSV::MalformedCSVError, before anything is yielded, for an unusable file.
  def import_csv(file)
    imported = 0
    errors = []
    rows = CSV.parse(read_csv(file), headers: true)
    groups = rows.group_by { |r| r["name"]&.strip.presence }
    groups.delete(nil)

    groups.each do |name, group_rows|
      description = group_rows.first["description"]&.strip.presence
      criteria = {}
      group_rows.each do |row|
        key = row["key"]&.strip
        value = row["value"]&.strip
        criteria[key] = value if key.present? && value.present?
      end

      record = yield(name, description, criteria)
      if record.persisted?
        imported += 1
      else
        errors << { name: name, message: record.errors.full_messages.join(", ") }
      end
    end

    [imported, errors]
  end

  # Returns the upload as UTF-8 text, without the byte order mark that Excel's
  # "CSV UTF-8" starts with. Anything else is refused whole, before a row is read.
  def read_csv(file)
    # A form field or a JSON body can send any shape under the same name.
    raise CSV::MalformedCSVError.new("The file parameter must be an uploaded file", 1) unless file.is_a?(ActionDispatch::Http::UploadedFile)

    contents = file.read

    # Postgres cannot take a null byte in text, and RejectNullBytes leaves file
    # contents to whoever reads them. CSV parses one without complaint, and it is
    # valid UTF-8, so it needs its own check. Every UTF-16 file has them.
    if (position = contents.index("\0"))
      line = contents[0, position].count("\n") + 1
      raise CSV::MalformedCSVError.new("Unexpected null byte (the file must be UTF-8 text)", line)
    end

    # An upload is read as binary: unconverted, a non-ASCII criterion key cannot be
    # written as JSON, and a byte order mark becomes part of the first header.
    contents.force_encoding(Encoding::UTF_8)
    unless contents.valid_encoding?
      line = contents.each_line.find_index { |text| !text.valid_encoding? } + 1
      raise CSV::MalformedCSVError.new("Invalid byte sequence (the file must be UTF-8 text)", line)
    end

    contents.delete_prefix("\uFEFF")
  end
end

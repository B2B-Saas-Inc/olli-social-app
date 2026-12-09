# frozen_string_literal: true

# Checks an image uploaded to Studio by its declared and its detected type, as
# AssetsController does, so a renamed file of another kind is refused.
module StudioUploads
  extend ActiveSupport::Concern

  private

  # Why +file+ is refused, or nil.
  def image_refusal(file, types, max_bytes)
    return "Choose an image to upload." unless file.is_a?(ActionDispatch::Http::UploadedFile)
    return "Upload a #{type_names(types)} image." unless types.include?(file.content_type)
    return "The image is larger than #{max_bytes / 1.megabyte} MB." if file.size > max_bytes

    name = ActiveStorage::Filename.new(file.original_filename.to_s).to_s
    detected = Marcel::MimeType.for(file.open, name: name, declared_type: file.content_type)
    file.rewind
    "Upload a #{type_names(types)} image." unless types.include?(detected)
  end

  def type_names(types)
    types.map { |type| type.split("/").last.upcase }.to_sentence(two_words_connector: " or ", last_word_connector: " or ")
  end
end

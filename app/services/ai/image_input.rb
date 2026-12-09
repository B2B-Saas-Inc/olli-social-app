# frozen_string_literal: true

module Ai
  # Prepares an uploaded picture for a vision model: shrinks it so the long
  # edge fits what the providers read at full detail, and re-encodes anything
  # that is not PNG or JPEG as PNG.
  module ImageInput
    class Unreadable < StandardError; end

    MAX_EDGE = 1568
    PASSTHROUGH_TYPES = %w[image/png image/jpeg].freeze

    Prepared = Struct.new(:data, :media_type, :width, :height, keyword_init: true)

    module_function

    # +blob+ is an ActiveStorage::Blob. Vips reads lazily, so all of the work
    # happens while the downloaded file still exists.
    def prepare(blob)
      require "vips"

      blob.open do |file|
        image = Vips::Image.new_from_file(file.path).autorot
        scale = MAX_EDGE.to_f / [image.width, image.height].max

        if scale >= 1 && PASSTHROUGH_TYPES.include?(blob.content_type)
          next Prepared.new(data: File.binread(file.path), media_type: blob.content_type,
                            width: image.width, height: image.height)
        end

        image = image.resize(scale) if scale < 1
        jpeg = blob.content_type == "image/jpeg"
        data = jpeg ? image.jpegsave_buffer(Q: 88) : image.pngsave_buffer
        Prepared.new(data: data, media_type: jpeg ? "image/jpeg" : "image/png", width: image.width, height: image.height)
      end
    rescue Vips::Error => e
      raise Unreadable, e.message
    end

    def describe(data, media_type)
      "[#{media_type} image, #{(data.bytesize / 1024.0).round} KB]"
    end
  end
end

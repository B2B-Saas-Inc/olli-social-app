# frozen_string_literal: true

module Assets
  # Merges videos of the same content into one Library asset with several
  # sizes, splits a size back out, and makes another size the main one.
  class SizeGroup
    class Refused < StandardError; end

    def initialize(main)
      @main = main
    end

    # Adds the given videos, and any sizes they already hold, to this video.
    def merge(others)
      refuse "Choose the main video of the group to merge into." if @main.rendition_of_id
      refuse "Only videos can be merged." unless mergeable?(@main)
      refuse "Choose at least one other video to merge." if others.empty?
      refuse "A video can't be merged into itself." if others.any? { |other| other.id == @main.id }

      incoming = others.flat_map { |other| [other, *other.sizes] }.uniq(&:id)
      refuse "Only videos with a file can be merged." unless incoming.all? { |asset| mergeable?(asset) }
      total = (@main.group.map(&:id) | incoming.map(&:id)).size
      refuse "A video holds at most #{Asset::MAX_SIZES} sizes; this would make #{total}." if total > Asset::MAX_SIZES

      Asset.transaction do
        # Sizes first, so no main is left holding sizes when it becomes one.
        incoming.sort_by { |asset| asset.rendition_of_id ? 0 : 1 }.each do |asset|
          next if asset.rendition_of_id == @main.id

          asset.update!(rendition_of_id: @main.id)
        end
      end
      @main.sizes.reset
      @main
    end

    # The size becomes an asset of its own again.
    def split(size)
      refuse "That video is not a size of this one." unless size.rendition_of_id == @main.id

      size.update!(rendition_of_id: nil)
      size
    end

    # The size becomes the one the Library lists; the others follow it.
    def make_main(size)
      return @main if size.id == @main.id

      refuse "That video is not a size of this one." unless size.rendition_of_id == @main.id

      Asset.transaction do
        others = @main.sizes.where.not(id: size.id).to_a
        size.update!(rendition_of_id: nil)
        others.each { |other| other.update!(rendition_of_id: size.id) }
        @main.update!(rendition_of_id: size.id)
      end
      size.sizes.reset
      size
    end

    private

    def mergeable?(asset)
      asset.asset_type_video? && asset.file.attached? && asset.workspace_id == @main.workspace_id
    end

    def refuse(message)
      raise Refused, message
    end
  end
end

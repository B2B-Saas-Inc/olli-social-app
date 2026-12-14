# frozen_string_literal: true

module Studio
  class ServerRender
    # Makes a brand kit's uploaded and Google families drawable on the server:
    # each file is written once to tmp/brand_fonts (named by its storage key,
    # which never changes) and given to Pango. Pango knows a font by the
    # family name inside the file, which for an upload can differ from the
    # name the workspace gave it, so this answers the name to draw with.
    # A WOFF2 file's name can't be read here; it is tried under the
    # workspace's name. A family with no usable file is left out, and is
    # drawn in Inter.
    module BrandFontFiles
      DIR = Rails.root.join("tmp/brand_fonts")

      module_function

      # { kit family => Pango family } for +sources+ (BrandKit "font_sources").
      def prepare(workspace, sources)
        Array(sources&.values).uniq { |font| font["family"] }.each_with_object({}) do |font, names|
          next if Fonts::FILES.key?(font["family"])

          drawable = files_for(workspace, font).filter_map { |file| register(file) }
          names[font["family"]] = drawable.first if drawable.any?
        end
      end

      def files_for(workspace, font)
        case font["source"]
        when "upload" then workspace.brand_fonts.of_family(font["family"]).with_attached_file.to_a
        when "google"
          GoogleFontFile.of_family(font["family"]).with_attached_file.to_a.tap do |files|
            BrandFonts::GoogleFiles.prepare_later([font]) if files.empty?
          end
        else []
        end
      end

      # The Pango family for +file+, or nil when it can't be used.
      def register(file)
        return nil unless file.file.attached?

        path = DIR.join("#{file.file.blob.key}.#{file.file_format}")
        write(path, file) unless path.exist?
        family = BrandFonts::Sfnt.family(path.binread).presence || file.family
        Fonts.add!(family, path.to_s)
        family
      rescue StandardError => e
        Rails.logger.warn("[Studio::ServerRender] brand font #{file.id} not usable: #{e.class}")
        nil
      end

      def write(path, file)
        FileUtils.mkdir_p(DIR)
        partial = "#{path}.#{SecureRandom.hex(4)}.part"
        File.binwrite(partial, file.file.download)
        File.rename(partial, path)
      end
    end
  end
end

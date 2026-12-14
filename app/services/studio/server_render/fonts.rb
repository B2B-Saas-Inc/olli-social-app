# frozen_string_literal: true

module Studio
  class ServerRender
    # The twelve Studio families, from vendor/fonts/studio, and any brand kit
    # family BrandFontFiles adds. Pango finds a file by the family name inside
    # it once libvips has been given it, so every vendored file is registered
    # the first time a font is needed.
    module Fonts
      ROOT = Rails.root.join("vendor/fonts/studio")
      FILES = {
        "Inter" => %w[inter/Inter[opsz,wght].ttf],
        "Poppins" => %w[Light Regular Medium SemiBold Bold ExtraBold Black Thin ExtraLight].map { |w| "poppins/Poppins-#{w}.ttf" },
        "Montserrat" => %w[montserrat/Montserrat[wght].ttf],
        "Playfair Display" => %w[playfairdisplay/PlayfairDisplay[wght].ttf playfairdisplay/PlayfairDisplay-Italic[wght].ttf],
        "DM Serif Display" => %w[dmserifdisplay/DMSerifDisplay-Regular.ttf dmserifdisplay/DMSerifDisplay-Italic.ttf],
        "Roboto" => %w[roboto/Roboto[wdth,wght].ttf],
        "Lato" => %w[lato/Lato-Regular.ttf lato/Lato-Bold.ttf lato/Lato-Black.ttf],
        "Oswald" => %w[oswald/Oswald[wght].ttf],
        "Bebas Neue" => %w[bebasneue/BebasNeue-Regular.ttf],
        "Space Grotesk" => %w[spacegrotesk/SpaceGrotesk[wght].ttf],
        "Merriweather" => %w[merriweather/Merriweather[opsz,wdth,wght].ttf],
        "Archivo Black" => %w[archivoblack/ArchivoBlack-Regular.ttf]
      }.freeze
      FALLBACK = "Inter"

      LOCK = Mutex.new

      module_function

      # The family to draw with: the one asked for, else Inter.
      def family(name)
        FILES.key?(name) || added.key?(name) ? name : FALLBACK
      end

      # Gives Pango a font file from outside vendor/fonts/studio, under the
      # family name stored inside it.
      def add!(family, path)
        LOCK.synchronize do
          next if added[family]&.include?(path)

          Vips::Image.text("a", fontfile: path, dpi: 72)
          (added[family] ||= []) << path
        end
      end

      def added
        @added ||= {}
      end

      def register!
        return if @registered

        LOCK.synchronize do
          next if @registered

          FILES.each_value do |files|
            files.each do |file|
              path = ROOT.join(file).to_s
              Vips::Image.text("a", fontfile: path, dpi: 72) if File.exist?(path)
            end
          end
          @registered = true
        end
      end

      # [ascent, descent] in em, from the font's hhea table: what a browser
      # centres "middle" text on.
      def metrics(family)
        @metrics ||= {}
        @metrics[family] ||= if FILES.key?(family)
                               read_metrics(ROOT.join(FILES.fetch(family).first))
                             else
                               BrandFonts::Sfnt.metrics(File.binread(added.fetch(family).first)) || [0.97, 0.24]
                             end
      end

      def read_metrics(path)
        File.open(path, "rb") do |io|
          tables = table_offsets(io)
          io.seek(tables.fetch("head") + 18)
          units = io.read(2).unpack1("n").to_f
          io.seek(tables.fetch("hhea") + 4)
          ascent, descent = io.read(4).unpack("s>s>")
          [ascent / units, -descent / units]
        end
      rescue StandardError
        [0.97, 0.24]
      end

      def table_offsets(io)
        count = io.read(12).unpack1("@4n")
        io.read(count * 16).unpack("a4NNN" * count).each_slice(4).to_h { |tag, _sum, offset, _length| [tag, offset] }
      end
    end
  end
end

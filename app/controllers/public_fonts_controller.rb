# frozen_string_literal: true

# Serves the font files a Link in bio page uses, from the page's own domain
# (/_fonts/<id>), so a visitor's browser never asks a font host for them and
# no cross-origin rules are needed. Handles can't start with "_", so the path
# can't be a page. Uploaded brand fonts and Olli's copies of Google fonts are
# both served by their id; a file never changes under an id, so browsers may
# keep it for a year. Built on Metal like the pages: no session or cookies.
class PublicFontsController < ActionController::Metal
  CACHE = ActiveSupport::Cache::MemoryStore.new(size: 24.megabytes, expires_in: 10.minutes)
  UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/

  # GET /_fonts/:id
  def show
    font = find(params[:id].to_s)
    return not_found unless font

    data = CACHE.fetch(font.id) { font.file.download }
    headers["Content-Type"] = font.content_type
    headers["Cache-Control"] = "public, max-age=31536000, immutable"
    headers["Access-Control-Allow-Origin"] = "*"
    headers["X-Content-Type-Options"] = "nosniff"
    self.status = 200
    self.response_body = data
  end

  private

  def find(id)
    return nil unless UUID.match?(id)

    font = BrandFont.find_by(id: id) || GoogleFontFile.find_by(id: id)
    font if font&.file&.attached?
  end

  def not_found
    headers["Content-Type"] = "text/plain; charset=utf-8"
    self.status = 404
    self.response_body = "Not found"
  end
end

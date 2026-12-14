# frozen_string_literal: true

module Api
  module V1
    # Font files a workspace uploads for its brand kit (WOFF2, WOFF, TTF or OTF,
    # up to 5 MB each), and the Google Fonts catalog the kit's font picker
    # searches. Members read; admins upload and delete, as with the kit.
    class BrandFontsController < BaseController
      before_action :set_font, only: %i[file destroy]

      # GET /v1/workspaces/:workspace_id/brand_kit/fonts
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        fonts = policy_scope(current_workspace.brand_fonts).with_attached_file.ordered
        render json: { data: fonts.map { |font| BrandFontSerializer.new(font).as_json } }
      end

      # POST /v1/workspaces/:workspace_id/brand_kit/fonts
      # Multipart: file, family, weight (100-900), style (normal|italic),
      # category (what it looks closest to, for the fallback).
      def create
        font = current_workspace.brand_fonts.build(uploaded_by_id: current_user.id)
        authorize font

        file = params[:file]
        if (refusal = file_refusal(file))
          return render_error(refusal, status: :unprocessable_content, code: "INVALID_FONT")
        end

        font.assign_attributes(font_params.merge(file_format: BrandFont.detect_format(file.tempfile)))
        font.file.attach(io: file.tempfile, filename: font.filename, content_type: font.content_type,
                         identify: false)
        if font.save
          render json: { data: BrandFontSerializer.new(font).as_json }, status: :created
        else
          render_error(font.errors.full_messages.to_sentence, status: :unprocessable_content, details: font.errors.full_messages)
        end
      end

      # DELETE /v1/workspaces/:workspace_id/brand_kit/fonts/:id
      # A kit that names the family falls back to Inter, or to the Google font
      # of that name, once its last file is gone.
      def destroy
        authorize @font
        @font.destroy!
        head :no_content
      end

      # GET /v1/workspaces/:workspace_id/brand_kit/fonts/:id/file
      # The bytes, for the app to load with the FontFace API.
      def file
        authorize @font
        expires_in 1.hour, public: false
        send_data @font.file.download, type: @font.content_type, disposition: "inline", filename: @font.filename
      end

      # GET /v1/workspaces/:workspace_id/brand_kit/google_fonts
      def google
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        expires_in 1.hour, public: false
        render json: { data: BrandFonts::Catalog.all }
      end

      private

      def set_font
        @font = current_workspace.brand_fonts.find(params[:id])
      end

      def font_params
        params.permit(:family, :weight, :style, :category).to_h.symbolize_keys.tap do |attrs|
          attrs[:weight] = attrs[:weight].to_i if attrs.key?(:weight)
          attrs[:category] = "sans-serif" if attrs[:category].blank?
        end
      end

      # Why the upload is refused, or nil. The bytes decide what it is: a
      # filename or declared type can't make an image a font.
      def file_refusal(file)
        return "Choose a font file to upload." unless file.is_a?(ActionDispatch::Http::UploadedFile)
        return "A font file can be at most #{BrandFont::MAX_BYTES / 1.megabyte} MB." if file.size > BrandFont::MAX_BYTES
        return "Upload a WOFF2, WOFF, TTF or OTF font file." unless BrandFont.detect_format(file.tempfile)

        nil
      end
    end
  end
end

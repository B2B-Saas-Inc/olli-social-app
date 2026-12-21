# frozen_string_literal: true

module Assets
  # A video goes from the caller to storage without passing through the API:
  # start hands out a short-lived address to PUT it to, and finish checks what
  # arrived and turns it into a Library asset. Only a blob that this same user
  # started in this same workspace can be finished, so a signed ID learned
  # elsewhere cannot attach someone else's file.
  class VideoUpload
    class Refused < StandardError; end

    VIDEO_TYPES = %w[video/mp4 video/quicktime video/webm].freeze
    MAX_BYTES = 500.megabytes
    PURPOSE = "asset_video_upload"
    SIGNED_ID_LIFETIME = 1.hour
    # Base64 of a 16-byte MD5 digest.
    CHECKSUM = %r{\A[A-Za-z0-9+/]{22}==\z}

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    # The stored-file record plus where and how to upload to it.
    def start(filename:, content_type:, byte_size:, checksum:)
      filename = filename.to_s.strip
      size = Integer(byte_size, exception: false)
      raise Refused, "filename is required." if filename.blank? || filename.length > 255
      raise Refused, "content_type must be one of #{VIDEO_TYPES.join(", ")}." unless VIDEO_TYPES.include?(content_type)
      raise Refused, "byte_size must be between 1 byte and #{MAX_BYTES / 1.megabyte} MB." unless size&.between?(1, MAX_BYTES)
      raise Refused, "checksum must be the base64 MD5 digest of the file." unless checksum.to_s.match?(CHECKSUM)

      blob = ActiveStorage::Blob.create_before_direct_upload!(
        filename: filename, byte_size: size, checksum: checksum, content_type: content_type,
        metadata: { "upload_purpose" => PURPOSE, "workspace_id" => @workspace.id, "user_id" => @user.id }
      )
      # Only the Disk service (development and test) builds its address from these.
      ActiveStorage::Current.url_options ||= Rails.application.config.action_mailer.default_url_options
      {
        signed_id: blob.signed_id(expires_in: SIGNED_ID_LIFETIME),
        url: blob.service_url_for_direct_upload,
        headers: blob.service_headers_for_direct_upload,
        max_bytes: MAX_BYTES
      }
    end

    # The finished upload as [blob, detected content type]. A file that is not
    # a video, whatever it was declared as, is deleted.
    def claim(signed_id)
      blob = ActiveStorage::Blob.find_signed(signed_id.to_s)
      unless blob && blob.metadata.values_at("upload_purpose", "workspace_id", "user_id") == [PURPOSE, @workspace.id, @user.id] &&
             !ActiveStorage::Attachment.exists?(blob_id: blob.id)
        raise Refused, "That upload was not started by you in this workspace, or has already been used."
      end
      raise Refused, "The video has not finished uploading." unless blob.service.exist?(blob.key)

      detected = detect(blob)
      unless VIDEO_TYPES.include?(detected)
        blob.purge
        raise Refused, "The uploaded file is not an MP4, MOV or WebM video."
      end

      [blob, detected]
    end

    private

    def detect(blob)
      head = blob.service.download_chunk(blob.key, 0...4096)
      Marcel::MimeType.for(StringIO.new(head), name: blob.filename.to_s)
    end
  end
end

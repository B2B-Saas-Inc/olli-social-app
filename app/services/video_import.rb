# frozen_string_literal: true

# Downloads a video from a public web address into a file. PublicWebFetch pins
# each hop to a checked public address and caps the size.
class VideoImport
  include PublicWebFetch

  # Servers often send a video as a plain byte stream; the bytes decide the type.
  DECLARED_TYPES = (Assets::VideoUpload::VIDEO_TYPES + %w[application/octet-stream binary/octet-stream]).freeze
  TOTAL_TIME = 20.minutes

  # Writes the video to `sink` and returns its content type. Raises Unavailable
  # for anything that is not a public video within the size limit.
  def fetch(url, sink)
    raise Unavailable unless url.is_a?(String) && url.bytesize <= 4096

    Timeout.timeout(TOTAL_TIME) { download(URI.parse(url), Assets::VideoUpload::MAX_BYTES, DECLARED_TYPES, sink: sink) }
    sink.flush
    sink.rewind
    type = Marcel::MimeType.for(sink)
    sink.rewind
    raise Unavailable unless Assets::VideoUpload::VIDEO_TYPES.include?(type)

    type
  rescue URI::Error, SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError, Net::HTTPBadResponse
    raise Unavailable
  end
end

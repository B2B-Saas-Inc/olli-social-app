# frozen_string_literal: true

require "open3"
require "json"

module Media
  # Reads a video's shape and first frame with ffprobe and ffmpeg. Both read a
  # local file only, run with a time limit, and return nil when they can't.
  module VideoFrame
    TIMEOUT_SECONDS = 60
    MAX_FRAME_WIDTH = 1280

    module_function

    def available?
      system("ffmpeg", "-version", out: File::NULL, err: File::NULL)
    end

    # { width:, height:, duration: } as the video is shown, or nil.
    def probe(path)
      out, status = run("ffprobe", "-v", "error", "-protocol_whitelist", "file",
                        "-select_streams", "v:0",
                        "-show_entries", "stream=width,height:stream_side_data=rotation:stream_tags=rotate:format=duration",
                        "-of", "json", path.to_s)
      return unless status&.success?

      data = JSON.parse(out)
      stream = Array(data["streams"]).first or return
      width = stream["width"].to_i
      height = stream["height"].to_i
      return unless width.positive? && height.positive?

      width, height = height, width if quarter_turn?(stream)
      duration = data.dig("format", "duration").to_f
      { width: width, height: height, duration: duration.positive? ? duration.round(3) : nil }
    rescue JSON::ParserError
      nil
    end

    # The first frame as JPEG bytes, at most MAX_FRAME_WIDTH wide, or nil.
    def first_frame(path)
      out, status = run("ffmpeg", "-nostdin", "-v", "error", "-protocol_whitelist", "file",
                        "-i", path.to_s, "-frames:v", "1",
                        "-vf", "scale='min(#{MAX_FRAME_WIDTH},iw)':-2",
                        "-q:v", "3", "-f", "image2", "-c:v", "mjpeg", "pipe:1")
      out if status&.success? && out.start_with?("\xFF\xD8".b)
    end

    def quarter_turn?(stream)
      rotation = stream.dig("tags", "rotate") || Array(stream["side_data_list"]).filter_map { |side| side["rotation"] }.first
      (rotation.to_i.abs % 180) == 90
    end

    # stdout as binary and the exit status; a missing binary gives nil.
    def run(*command)
      out, _err, status = Open3.capture3("timeout", TIMEOUT_SECONDS.to_s, *command, binmode: true)
      [out, status]
    rescue Errno::ENOENT
      [nil, nil]
    end
  end
end

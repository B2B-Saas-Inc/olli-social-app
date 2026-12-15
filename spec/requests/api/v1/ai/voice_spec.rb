# frozen_string_literal: true

require "rails_helper"

# Voice input and spoken replies for the Ask Olli panel.
RSpec.describe "Avatar voice", type: :request do
  let(:workspace) { create(:workspace) }
  let(:headers) { auth_headers_for(workspace.owner) }
  let(:base) { "/v1/workspaces/#{workspace.id}/ai/voice" }
  let(:voice) { instance_double(Ai::VoiceService) }

  before do
    put_on_plan(workspace, "team")
    allow(Ai::VoiceService).to receive(:new).and_return(voice)
  end

  def upload(type, bytes = "audio-bytes")
    Rack::Test::UploadedFile.new(StringIO.new(bytes), type, original_filename: "recording")
  end

  describe "transcribe" do
    it "passes the recording's bytes and real format to the service and returns its text" do
      allow(voice).to receive(:transcribe).and_return(text: "Draft a post", language: "en")

      post "#{base}/transcribe", params: { audio: upload("audio/mp4") }, headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("data" => { "text" => "Draft a post", "language" => "en" })
      expect(voice).to have_received(:transcribe)
        .with(audio_data: "audio-bytes", content_type: "audio/mp4", filename: "recording.mp4")
    end

    it "accepts a codec suffix on the type" do
      allow(voice).to receive(:transcribe).and_return(text: "Hi", language: "en")

      post "#{base}/transcribe", params: { audio: upload("audio/webm;codecs=opus") }, headers: headers

      expect(voice).to have_received(:transcribe).with(hash_including(content_type: "audio/webm",
                                                                      filename: "recording.webm"))
    end

    it "refuses a file that is not audio without calling the provider" do
      allow(voice).to receive(:transcribe)

      post "#{base}/transcribe", params: { audio: upload("text/plain") }, headers: headers

      expect(response).to have_http_status(:unsupported_media_type)
      expect(voice).not_to have_received(:transcribe)
    end

    it "refuses an oversized recording" do
      allow(voice).to receive(:transcribe)

      post "#{base}/transcribe", params: { audio: upload("audio/webm", "a" * (10.megabytes + 1)) }, headers: headers

      expect(response).to have_http_status(413)
      expect(voice).not_to have_received(:transcribe)
    end

    it "answers a provider failure with a retryable error" do
      allow(voice).to receive(:transcribe).and_raise(Ai::VoiceService::VoiceServiceError, "boom")

      post "#{base}/transcribe", params: { audio: upload("audio/webm") }, headers: headers

      expect(response).to have_http_status(:bad_gateway)
      expect(response.parsed_body.dig("error", "code")).to eq("VOICE_FAILED")
    end
  end

  describe "synthesize" do
    it "returns playable MP3 bytes, not JSON" do
      allow(voice).to receive(:synthesize).and_return(audio_data: "ID3mp3", content_type: "audio/mpeg")

      post "#{base}/synthesize", params: { text: "Hello" }, headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("audio/mpeg")
      expect(response.body).to eq("ID3mp3")
    end
  end
end

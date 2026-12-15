# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::VoiceService do
  before { stub_const("ENV", ENV.to_h.merge("ELEVENLABS_API_KEY" => "test-key")) }

  def capture_form_fields
    fields = []
    allow(Net::HTTP::Post).to receive(:new).and_wrap_original do |original, *args|
      original.call(*args).tap do |request|
        allow(request).to receive(:set_form).and_wrap_original do |set_form, params, *rest|
          fields.replace(params)
          set_form.call(params, *rest)
        end
      end
    end
    fields
  end

  def stub_transcription(text: " Hello ")
    stub_request(:post, "https://api.elevenlabs.io/v1/speech-to-text")
      .with(headers: { "xi-api-key" => "test-key", "Content-Type" => %r{\Amultipart/form-data} })
      .to_return(status: 200, body: { text: text, language_code: "en" }.to_json)
  end

  it "returns the trimmed transcript" do
    stub = stub_transcription

    result = described_class.new.transcribe(audio_data: "bytes", content_type: "audio/mp4", filename: "recording.mp4")

    expect(result).to eq(text: "Hello", language: "en")
    expect(stub).to have_been_requested
  end

  it "uploads the recording as the multipart field file, with its real format" do
    stub_transcription
    fields = capture_form_fields

    described_class.new.transcribe(audio_data: "bytes", content_type: "audio/mp4", filename: "recording.mp4")

    expect(fields.map(&:first)).to eq(%w[model_id file])
    expect(fields.first.last).to eq("scribe_v2")
    expect(fields.last[1].read).to eq("bytes")
    expect(fields.last.last).to eq(filename: "recording.mp4", content_type: "audio/mp4")
  end

  it "turns a provider error into a VoiceServiceError" do
    stub_request(:post, "https://api.elevenlabs.io/v1/speech-to-text")
      .to_return(status: 400, body: { detail: "bad file" }.to_json)

    expect { described_class.new.transcribe(audio_data: "x", content_type: "audio/webm", filename: "recording.webm") }
      .to raise_error(Ai::VoiceService::VoiceServiceError, /400/)
  end

  it "turns a timeout into a VoiceServiceError" do
    stub_request(:post, "https://api.elevenlabs.io/v1/speech-to-text").to_timeout

    expect { described_class.new.transcribe(audio_data: "x", content_type: "audio/webm", filename: "recording.webm") }
      .to raise_error(Ai::VoiceService::VoiceServiceError)
  end

  it "synthesizes through a connection that builds without extra middleware" do
    stub_request(:post, %r{https://api.elevenlabs.io/v1/text-to-speech/})
      .to_return(status: 200, body: "ID3mp3")

    expect(described_class.new.synthesize(text: "Hi")).to eq(audio_data: "ID3mp3", content_type: "audio/mpeg")
  end
end

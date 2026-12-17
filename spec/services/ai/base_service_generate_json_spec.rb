# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::BaseService, "#generate_json" do
  [Ai::GeminiService, Ai::AnthropicService, Ai::OpenaiService].each do |klass|
    it "#{klass.name} passes the system prompt on to the model" do
      service = klass.allocate
      allow(service).to receive(:generate_text).and_return(content: '{"ok": true}')

      expect(service.generate_json(prompt: "Go", schema: { type: "object" }, system_prompt: "Rules")).to eq("ok" => true)
      expect(service).to have_received(:generate_text).with(hash_including(system_prompt: "Rules"))
    end
  end
end

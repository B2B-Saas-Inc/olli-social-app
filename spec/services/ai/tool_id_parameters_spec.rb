# frozen_string_literal: true

require "rails_helper"

# Record ids are UUIDs, so a tool parameter that takes one has to be declared a
# string. The avatar's tools are defined twice: in the registry the chat uses,
# and in the older AvatarTools dispatcher.
RSpec.shared_examples "tool id parameters" do
  let(:id_types) do
    tool_parameters.flat_map do |tool, parameters|
      parameters.fetch(:properties, {}).filter_map do |name, property|
        ["#{tool}.#{name}", property[:type].to_s] if name.to_s.end_with?("_id")
      end
    end.to_h
  end

  it "declares every *_id parameter as a string" do
    expect(id_types).to include("create_calendar_event.campaign_id")
    expect(id_types.reject { |_parameter, type| type == "string" }).to eq({})
  end
end

RSpec.describe Ai::AvatarToolRegistry do
  it_behaves_like "tool id parameters" do
    let(:tool_parameters) do
      described_class.schema_definitions.to_h { |tool| tool[:function].values_at(:name, :parameters) }
    end
  end

  describe Ai::AvatarTools do
    it_behaves_like "tool id parameters" do
      let(:tool_parameters) do
        described_class.new(workspace: nil, user: nil).tool_definitions
                       .to_h { |tool| tool.values_at(:name, :parameters) }
      end
    end
  end
end

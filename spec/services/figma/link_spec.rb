# frozen_string_literal: true

require "rails_helper"

RSpec.describe Figma::Link do
  it "reads the file and the frame, writing the frame's id the way the API does", :aggregate_failures do
    link = described_class.parse("https://www.figma.com/design/AbCdEfGhIjKlMnOp/Social-posts?node-id=12-345&t=abc")

    expect(link).to have_attributes(file_key: "AbCdEfGhIjKlMnOp", node_id: "12:345")
    expect(link.url).to eq("https://www.figma.com/design/AbCdEfGhIjKlMnOp/?node-id=12-345")
  end

  it "takes the older file address and an already-encoded id" do
    expect(described_class.parse("https://figma.com/file/AbCdEfGhIjKlMnOp/x?node-id=1%3A2")).to have_attributes(node_id: "1:2")
  end

  it "reads a branch by the branch's own key" do
    link = described_class.parse("https://www.figma.com/design/AbCdEfGhIjKlMnOp/branch/ZyXwVuTsRqPoNmLk/x?node-id=1-2")

    expect(link.file_key).to eq("ZyXwVuTsRqPoNmLk")
  end

  it "refuses anything that is not a link to one frame", :aggregate_failures do
    ["", "not a link", "https://www.figma.com/design/AbCdEfGhIjKlMnOp/x", "http://www.figma.com/design/AbCdEfGhIjKlMnOp/x?node-id=1-2",
     "https://figma.com.evil.test/design/AbCdEfGhIjKlMnOp/x?node-id=1-2", "https://www.figma.com/community/file/123?node-id=1-2",
     "https://www.figma.com/design/AbCdEfGhIjKlMnOp/x?node-id=abc"].each do |raw|
      expect(described_class.parse(raw)).to be_nil
    end
  end
end

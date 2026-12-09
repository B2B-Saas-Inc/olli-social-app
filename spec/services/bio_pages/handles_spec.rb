# frozen_string_literal: true

require "rails_helper"

RSpec.describe BioPages::Handles do
  it "accepts plain handles in any case, with or without an @" do
    expect(described_class.problem("Acme-Co")).to be_nil
    expect(described_class.problem("@acme_co")).to be_nil
    expect(described_class.normalize(" @Acme ")).to eq("acme")
  end

  it "refuses handles that are too short, too long or badly formed", :aggregate_failures do
    expect(described_class.problem("ab")).to include("3 to 30")
    expect(described_class.problem("a" * 31)).to include("3 to 30")
    expect(described_class.problem("-acme")).to include("letters")
    expect(described_class.problem("acme.co")).to include("letters")
    expect(described_class.problem("acme co")).to include("letters")
  end

  it "reserves paths, Olli's names, networks and blocked words", :aggregate_failures do
    %w[api admin robots instagram olli ollisocial official-help security paypal].each do |handle|
      expect(described_class.problem(handle)).to eq("That handle is reserved."), handle
    end
    expect(described_class.problem("mypornsite")).to eq("That handle is reserved.")
  end

  it "says a handle is taken, and holds a changed handle for 30 days", :aggregate_failures do
    page = create(:bio_page, handle: "acme")
    expect(described_class.problem("ACME")).to eq("That handle is taken.")
    expect(described_class.problem("acme", page: page)).to be_nil

    page.update!(handle: "acme-new")
    expect(described_class.problem("acme")).to eq("That handle is taken.")

    page.update_columns(handle_changed_at: 31.days.ago)
    expect(described_class.problem("acme")).to be_nil
  end
end

# frozen_string_literal: true

require "rails_helper"
require "open3"

# Without ENCRYPTION_KEY, integration tokens were encrypted with 32 zeros, a key
# anyone can read in this repository. daba98c made production refuse to boot;
# merge 2bc17b1 dropped that.
RSpec.describe "ENCRYPTION_KEY at boot" do # rubocop:disable RSpec/DescribeClass
  def boot(env, key)
    Open3.capture2e({ "RAILS_ENV" => env, "ENCRYPTION_KEY" => key },
                    "bin/rails", "runner", "puts 'booted with ' + Integration::ENCRYPTION_KEY",
                    chdir: Rails.root.to_s)
  end

  it "refuses to boot production without a key" do
    output, status = boot("production", nil)

    expect(status).not_to be_success
    expect(output).to include("ENCRYPTION_KEY must be set")
    expect(output).not_to include("booted with")
  end

  it "refuses to boot production with a key shorter than 32 bytes" do
    output, status = boot("production", "too-short")

    expect(status).not_to be_success
    expect(output).to include("ENCRYPTION_KEY must be set")
  end

  it "boots production with a 32 byte key" do
    output, status = boot("production", "k" * 32)

    expect(status).to be_success, output
    expect(output).to include("booted with #{"k" * 32}")
  end

  it "needs no key in development and test" do
    output, status = boot("test", nil)

    expect(status).to be_success, output
  end
end

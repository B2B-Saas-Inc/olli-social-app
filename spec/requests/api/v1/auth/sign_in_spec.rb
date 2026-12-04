# frozen_string_literal: true

require "rails_helper"

# A failed sign-in must not say whether anyone has registered the email, either
# in what it answers or in how long it takes.
RSpec.describe "Failed sign-in", type: :request do
  let!(:user) { create(:user, email: "ada@example.com", password: "password123!") }
  # What the registered password is stored at. Not User.stretches, which the test
  # environment sets below the lowest cost bcrypt will use.
  let(:stored_cost) { BCrypt::Password.new(user.encrypted_password).cost }
  let(:refusal) { [401, { "error" => "Invalid email or password." }] }

  # bcrypt is nearly all of the time a sign-in takes, so rather than timing
  # requests, record the cost of each hash one computes.
  def sign_in_costs(email, password)
    costs = []
    allow(BCrypt::Engine).to receive(:hash_secret).and_wrap_original do |original, secret, salt, *rest|
      costs << salt.split("$")[2].to_i
      original.call(secret, salt, *rest)
    end
    post "/v1/auth/sign_in", params: { user: { email: email, password: password } }, as: :json
    costs
  end

  def answer
    [response.status, response.parsed_body]
  end

  {
    "a registered email" => "ada@example.com",
    "an unregistered email" => "nobody@example.com"
  }.each do |description, email|
    it "hashes the password once, at the stored cost, for #{description}" do
      expect(sign_in_costs(email, "wrong-password")).to eq([stored_cost])
      expect(answer).to eq(refusal)
    end

    it "treats a password with a null byte as any wrong password for #{description}" do
      # The right password up to the null byte, which bcrypt cannot be given.
      expect(sign_in_costs(email, "password123!\u0000x")).to eq([stored_cost])
      expect(answer).to eq(refusal)
    end

    it "hashes nothing for #{description} when the password is blank" do
      expect(sign_in_costs(email, "")).to be_empty
      expect(answer).to eq(refusal)
    end
  end

  it "does not hash a second time for a correct password" do
    expect(sign_in_costs(user.email, "password123!")).to eq([stored_cost])
    expect(response).to have_http_status(:ok)
  end

  it "does not create an account for an unregistered email" do
    expect { sign_in_costs("nobody@example.com", "wrong-password") }.not_to change(User, :count)
  end
end

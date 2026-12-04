# frozen_string_literal: true

require "rails_helper"

# The cable accepts the tokens the HTTP API accepts, and no others.
RSpec.describe ApplicationCable::Connection, type: :channel do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:token) { token_for(user) }

  def token_for(account)
    Warden::JWTAuth::UserEncoder.new.call(account, :user, nil).first
  end

  def connect_with(token)
    connect "/cable?token=#{token}"
  end

  it "accepts a signed-in user's token in the query string" do
    connect_with(token)

    expect(connection.current_user).to eq(user)
  end

  it "accepts the token in the Authorization header" do
    connect "/cable", headers: { "Authorization" => "Bearer #{token}" }

    expect(connection.current_user).to eq(user)
  end

  it "accepts an admin's impersonation token until it expires" do
    claims = Warden::JWTAuth::PayloadUserHelper.payload_for_user(user, :user).merge(
      "aud" => nil, "exp" => 1.hour.from_now.to_i, ImpersonationGuard::CLAIM => create(:user, :superadmin).id
    )
    issued = Warden::JWTAuth::TokenEncoder.new.call(claims)

    connect_with(issued)
    expect(connection.current_user).to eq(user)

    travel_to(61.minutes.from_now) do
      expect { connect_with(issued) }.to have_rejected_connection
    end
  end

  it "rejects a connection with no token" do
    expect { connect "/cable" }.to have_rejected_connection
  end

  it "rejects a disabled account's token" do
    issued = token
    user.update!(disabled_at: Time.current)

    expect { connect_with(issued) }.to have_rejected_connection
  end

  it "rejects a token that was signed out" do
    JwtDenylist.revoke_jwt(Warden::JWTAuth::TokenDecoder.new.call(token), user)

    expect { connect_with(token) }.to have_rejected_connection
  end

  it "keeps accepting the user's other tokens after one is signed out" do
    other = token_for(user)
    JwtDenylist.revoke_jwt(Warden::JWTAuth::TokenDecoder.new.call(token), user)

    connect_with(other)

    expect(connection.current_user).to eq(user)
  end

  it "rejects an account that has not confirmed its email" do
    unconfirmed = create(:user, confirmed_at: nil)

    expect { connect_with(token_for(unconfirmed)) }.to have_rejected_connection
  end

  it "rejects a token signed with the app's secret that is not a sign-in token" do
    bare = JWT.encode({ sub: user.id }, ENV.fetch("DEVISE_JWT_SECRET_KEY"), "HS256")

    expect { connect_with(bare) }.to have_rejected_connection
  end

  it "rejects an expired token" do
    issued = token

    travel_to(25.hours.from_now) do
      expect { connect_with(issued) }.to have_rejected_connection
    end
  end

  it "rejects the token of a deleted account" do
    issued = token
    user.destroy!

    expect { connect_with(issued) }.to have_rejected_connection
  end

  it "rejects a token that does not decode" do
    expect { connect_with("not-a-token") }.to have_rejected_connection
  end
end

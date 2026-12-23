# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Which sites a browser lets call the API", type: :request do
  def allowed_origin_for(origin)
    options "/v1/auth/sign_in", headers: { "Origin" => origin, "Access-Control-Request-Method" => "POST" }
    response.headers["Access-Control-Allow-Origin"]
  end

  it "allows the web app and its staging site" do
    ["https://app.ollisocial.com", "https://staging.ollisocial.com"].each do |origin|
      expect(allowed_origin_for(origin)).to eq(origin)
    end
  end

  it "allows no other site" do
    ["https://evil.example", "https://staging.ollisocial.com.evil.example", "http://staging.ollisocial.com"].each do |origin|
      expect(allowed_origin_for(origin)).to be_nil
    end
  end
end

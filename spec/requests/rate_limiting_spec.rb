# frozen_string_literal: true

require "rails_helper"

# The throttles in config/initializers/rack_attack.rb. Contact sales has its own
# examples in spec/requests/api/v1/contact_sales_spec.rb.
RSpec.describe "Rate limiting", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  # The test cache is a null store, which never counts anything.
  around do |example|
    original = Rack::Attack.cache.store
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    freeze_time { example.run }
  ensure
    Rack::Attack.cache.store = original
  end

  # Behind Fly the last X-Forwarded-For entry is the app's own address, the
  # same for every visitor; Fly-Client-IP is the visitor.
  def visitor(ip)
    { "Fly-Client-IP" => ip, "X-Forwarded-For" => "#{ip}, 198.51.100.1" }
  end

  # A different address for each number, for limits that must not depend on it.
  def another_visitor(number)
    visitor("192.0.2.#{number + 1}")
  end

  def sign_in(email: "ada@example.com", headers: visitor("203.0.113.7"), path: "/v1/auth/sign_in")
    post path, params: { user: { email: email, password: "wrong-password" } }, headers: headers, as: :json
    response.status
  end

  def sign_up(headers: visitor("203.0.113.7"), path: "/v1/auth/sign_up")
    post path, params: { user: { email: "ada@example.com" } }, headers: headers, as: :json
    response.status
  end

  def resend_confirmation(email: "ada@example.com", headers: visitor("203.0.113.7"), path: "/v1/auth/confirmation")
    post path, params: { user: { email: email } }, headers: headers, as: :json
    response.status
  end

  def reset_password(email: "ada@example.com", headers: visitor("203.0.113.7"), path: "/v1/auth/password")
    post path, params: { user: { email: email } }, headers: headers, as: :json
    response.status
  end

  # Each is routed to the same action as the bare path.
  def spellings(path)
    ["#{path}.json", "#{path}.xml", "#{path}.%6Ason", "#{path}/", "#{path}.json/", path.gsub("/", "//")]
  end

  shared_examples "a per-visitor limit" do |limit:, period:|
    it "stops a visitor after #{limit} attempts" do
      statuses = Array.new(limit) { |n| attempt(n, visitor("203.0.113.7")) }
      expect(statuses).not_to include(429)

      expect(attempt(limit, visitor("203.0.113.7"))).to eq(429)
      expect(response.headers["Retry-After"]).to eq(period.to_i.to_s)
    end

    it "counts every spelling of the path the router accepts" do
      limit.times { |n| attempt(n, visitor("203.0.113.7")) }

      spellings(path).each_with_index do |spelling, n|
        expect(attempt(limit + n, visitor("203.0.113.7"), path: spelling)).to eq(429), spelling
      end
    end

    it "limits a visitor who only ever uses a format suffix" do
      statuses = Array.new(limit + 2) { |n| attempt(n, visitor("203.0.113.7"), path: "#{path}.json") }

      expect(statuses.first(limit)).not_to include(404, 429)
      expect(statuses.last(2)).to eq([429, 429])
    end

    it "does not let one visitor use up another's allowance" do
      (limit + 1).times { |n| attempt(n, visitor("203.0.113.7")) }

      expect(attempt(limit + 1, visitor("203.0.113.8"))).not_to eq(429)
    end

    it "falls back to the connecting address away from Fly" do
      (limit + 1).times { |n| attempt(n, { "REMOTE_ADDR" => "203.0.113.9" }) }

      expect(response).to have_http_status(:too_many_requests)
    end
  end

  describe "invitation lookups by address" do
    let(:path) { "/v1/invitations/no-such-token" }

    def attempt(_number, headers, path: self.path)
      get path, headers: headers
      response.status
    end

    # A format suffix names a token to the router here, so only the bare path
    # and its slash spellings are the same lookup.
    it "stops a visitor after 10 attempts" do
      statuses = Array.new(10) { |n| attempt(n, visitor("203.0.113.7")) }
      expect(statuses).to all(eq(404))

      expect(attempt(10, visitor("203.0.113.7"))).to eq(429)
      expect(attempt(11, visitor("203.0.113.7"), path: "/v1/invitations/another-token.json")).to eq(429)
      expect(attempt(12, visitor("203.0.113.8"))).to eq(404)
    end
  end

  describe "Google sign-in callbacks by address" do
    let(:path) { "/v1/auth/google_oauth2/callback" }

    def attempt(_number, headers, path: self.path)
      get path, headers: headers
      response.status
    end

    it_behaves_like "a per-visitor limit", limit: 5, period: 1.minute
  end

  describe "sign-in attempts by address" do
    let(:path) { "/v1/auth/sign_in" }

    # A new email each time, so only the address limit is in play.
    def attempt(number, headers, path: self.path)
      sign_in(email: "user#{number}@example.com", headers: headers, path: path)
    end

    it_behaves_like "a per-visitor limit", limit: 5, period: 20.seconds
  end

  describe "sign-ups by address" do
    let(:path) { "/v1/auth/sign_up" }

    def attempt(_number, headers, path: self.path)
      sign_up(headers: headers, path: path)
    end

    it_behaves_like "a per-visitor limit", limit: 3, period: 1.hour
  end

  describe "password reset requests by address" do
    let(:path) { "/v1/auth/password" }

    # A new email each time, so only the address limit is in play.
    def attempt(number, headers, path: self.path)
      reset_password(email: "user#{number}@example.com", headers: headers, path: path)
    end

    it_behaves_like "a per-visitor limit", limit: 5, period: 1.hour
  end

  describe "confirmation resends by address" do
    let(:path) { "/v1/auth/confirmation" }

    # A new email each time, so only the address limit is in play.
    def attempt(number, headers, path: self.path)
      resend_confirmation(email: "user#{number}@example.com", headers: headers, path: path)
    end

    it_behaves_like "a per-visitor limit", limit: 5, period: 1.hour
  end

  describe "account deletion attempts by address" do
    let(:path) { "/v1/profile" }

    # A new token each time, so only the address limit is in play.
    def attempt(number, headers, path: self.path)
      delete path, headers: headers.merge("Authorization" => "Bearer token-#{number}")
      response.status
    end

    it_behaves_like "a per-visitor limit", limit: 5, period: 1.hour
  end

  describe "Feed link previews by person" do
    include_context "with every module on"

    let(:workspace) { create(:workspace) }
    let(:member) { member_of(workspace) }

    before do
      allow_any_instance_of(LinkPreview).to receive(:read).and_raise(PublicWebFetch::Unavailable) # rubocop:disable RSpec/AnyInstance
    end

    def preview(number, user: member)
      post "/v1/workspaces/#{workspace.slug}/feed_items/preview", params: { url: "https://news.example/#{number}" },
                                                                  headers: auth_headers_for(user).merge(another_visitor(number)), as: :json
      response.status
    end

    it "allows 30 a minute per person, then stops them, from any address and any session" do
      expect(Array.new(30) { |n| preview(n) }).to all(eq(422))
      expect(preview(30)).to eq(429)
      expect(preview(31, user: member_of(workspace))).to eq(422)

      travel 61.seconds
      expect(preview(32)).to eq(422)
    end
  end

  describe "account deletion attempts by session token" do
    let!(:user) { create(:user) }
    let(:headers) { auth_headers_for(user) }

    # Every attempt comes from a new address, so only the token limit is in play.
    def guess(number, password: "wrong-password", headers: self.headers)
      delete "/v1/profile", params: { current_password: password },
                            headers: headers.merge(another_visitor(number)), as: :json
      response.status
    end

    it "stops the sixth password guess on one session from anywhere" do
      expect(Array.new(5) { |n| guess(n) }).to all(eq(422))

      expect(guess(5, password: "password123!")).to eq(429)
      expect(User.exists?(user.id)).to be(true)
    end

    it "leaves other sessions alone" do
      6.times { |n| guess(n) }

      expect(guess(6, headers: auth_headers_for(create(:user)))).to eq(422)
    end

    it "does not count profile reads" do
      6.times { |n| get "/v1/profile", headers: headers.merge(another_visitor(n)) }

      expect(response).to have_http_status(:ok)
      expect(guess(6)).to eq(422)
    end
  end

  # For the endpoints that email whoever owns the address. Examples need `path`.
  shared_examples "a per-email mailing limit" do
    def request_mail(email: "ada@example.com", headers: another_visitor(3), path: self.path)
      post path, params: { user: { email: email } }, headers: headers, as: :json
      response.status
    end

    # Every attempt comes from a new address, so only the email limit is in play.
    def exhaust(email = "ada@example.com")
      Array.new(3) { |n| request_mail(email: email, headers: another_visitor(n)) }
    end

    # The limit must not reveal whether anyone has registered the email.
    %w[registered unregistered].each do |kind|
      it "stops the fourth request for an #{kind} email from anywhere" do
        create(:user, email: "ada@example.com") if kind == "registered"
        expect(exhaust).to all(eq(200))

        expect(request_mail).to eq(429)
        expect(response.headers["Retry-After"]).to eq("3600")
      end
    end

    it "treats case and surrounding spaces as Devise does" do
      exhaust(" ADA@Example.com ")

      expect(request_mail).to eq(429)
    end

    it "counts form posts and query strings along with JSON" do
      request_mail(headers: another_visitor(0))
      post path, params: { user: { email: "ada@example.com" } }, headers: another_visitor(1)
      post "#{path}?user[email]=ada@example.com", headers: another_visitor(2)

      expect(request_mail).to eq(429)
    end

    it "counts every spelling of the path the router accepts" do
      exhaust

      spellings(path).each_with_index do |spelling, n|
        expect(request_mail(headers: another_visitor(3 + n), path: spelling)).to eq(429), spelling
      end
    end

    it "leaves other emails alone" do
      exhaust

      expect(request_mail(email: "grace@example.com")).to eq(200)
    end

    it "is separate from the sign-in limit on the same email" do
      exhaust

      expect(sign_in(headers: another_visitor(3))).to eq(401)
    end

    it "allows the email again after an hour" do
      exhaust

      travel 1.hour
      expect(request_mail).to eq(200)
    end
  end

  describe "confirmation resends by email" do
    let(:path) { "/v1/auth/confirmation" }

    it_behaves_like "a per-email mailing limit"
  end

  describe "password reset requests by email" do
    let(:path) { "/v1/auth/password" }

    it_behaves_like "a per-email mailing limit"

    it "is separate from the confirmation limit on the same email" do
      3.times { |n| reset_password(headers: another_visitor(n)) }

      expect(resend_confirmation(headers: another_visitor(3))).to eq(200)
    end
  end

  describe "sign-in attempts by email" do
    # Every attempt comes from a new address, so only the email limit is in play.
    def exhaust(email = "ada@example.com")
      5.times { |n| sign_in(email: email, headers: another_visitor(n)) }
    end

    it "stops the sixth JSON attempt on one account from anywhere" do
      statuses = Array.new(5) { |n| sign_in(headers: another_visitor(n)) }
      expect(statuses).to all(eq(401))

      expect(sign_in(headers: another_visitor(5))).to eq(429)
      expect(response.headers["Retry-After"]).to eq("60")
    end

    it "counts form posts and query strings along with JSON" do
      3.times { |n| sign_in(headers: another_visitor(n)) }
      post "/v1/auth/sign_in", params: { user: { email: "ada@example.com", password: "x" } }, headers: another_visitor(3)
      post "/v1/auth/sign_in?user[email]=ada@example.com&user[password]=x", headers: another_visitor(4)

      expect(sign_in(headers: another_visitor(5))).to eq(429)
    end

    it "treats case and surrounding spaces as Devise does" do
      exhaust(" ADA@Example.com ")

      expect(sign_in(headers: another_visitor(5))).to eq(429)
    end

    it "counts every spelling of the path the router accepts" do
      exhaust

      spellings("/v1/auth/sign_in").each_with_index do |spelling, n|
        expect(sign_in(headers: another_visitor(5 + n), path: spelling)).to eq(429), spelling
      end
    end

    it "leaves other accounts alone" do
      exhaust

      expect(sign_in(email: "grace@example.com", headers: another_visitor(5))).to eq(401)
    end

    it "still lets a real sign-in through, with a token" do
      user = create(:user, password: "password123!")

      post "/v1/auth/sign_in", params: { user: { email: user.email, password: "password123!" } }, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.headers["Authorization"]).to start_with("Bearer ")
    end

    {
      "a string where the user object belongs" => { user: "ada@example.com" },
      "a list where the user object belongs" => { user: ["ada@example.com"] },
      "a list where the email belongs" => { user: { email: ["ada@example.com"] } },
      "a number where the email belongs" => { user: { email: 42 } },
      "no user at all" => {}
    }.each do |description, params|
      it "does not fail on #{description}" do
        statuses = Array.new(6) do |n|
          post "/v1/auth/sign_in", params: params, headers: another_visitor(n), as: :json
          response.status
        end

        expect(statuses.uniq.size).to eq(1)
        expect(statuses.first).to be < 500
        expect(statuses.first).not_to eq(429)
      end
    end

    it "does not fail on a form post with a string where the user object belongs" do
      post "/v1/auth/sign_in", params: { user: "ada@example.com" }

      expect(response.status).to be < 500
    end

    # Rails rejects these itself; the throttle only has to stay out of the way.
    {
      "that is not JSON" => ["{not json", "application/json"],
      "whose form fields contradict each other" => ["user=a&user[email]=b", "application/x-www-form-urlencoded"]
    }.each do |description, (body, content_type)|
      it "reads no email from a body #{description}" do
        env = Rack::MockRequest.env_for("/v1/auth/sign_in", method: "POST", input: body, "CONTENT_TYPE" => content_type)

        expect(Rack::Attack.submitted_email(Rack::Attack::Request.new(env))).to be_nil
      end
    end

    it "rejects an invalidly encoded email without failing" do
      post "/v1/auth/sign_in", params: "{\"user\":{\"email\":\"\xff\xfe\"}}".b,
                               headers: { "Content-Type" => "application/json" }

      expect(response).to have_http_status(:bad_request)
    end
  end

  describe "Link in bio sign-ups by address" do
    def subscribe(headers)
      host! BioPages::Config.domain
      post "/nobody/subscribe", params: { name: "Sam", email: "sam@example.com" }, headers: headers
      response.status
    end

    it "allows 20 an hour from one visitor, not from everyone together" do
      statuses = Array.new(20) { subscribe(visitor("203.0.113.7")) }
      expect(statuses).not_to include(429)

      expect(subscribe(visitor("203.0.113.8"))).not_to eq(429)
      expect(subscribe(visitor("203.0.113.7"))).to eq(429)
    end

    it "allows the visitor again after an hour" do
      21.times { subscribe(visitor("203.0.113.7")) }

      travel 61.minutes
      expect(subscribe(visitor("203.0.113.7"))).not_to eq(429)
    end
  end

  describe "all requests by address" do
    def exhaust(headers)
      300.times { get "/up", headers: headers }
    end

    it "allows 300 requests in five minutes from one visitor, not from everyone together" do
      exhaust(visitor("203.0.113.7"))
      expect(response).to have_http_status(:ok)

      get "/up", headers: visitor("203.0.113.8")
      expect(response).to have_http_status(:ok)

      get "/up", headers: visitor("203.0.113.7")
      expect(response).to have_http_status(:too_many_requests)
      expect(response.headers["Retry-After"]).to eq("300")
    end

    # A path the proxy refuses, so nothing is sent to PostHog.
    it "does not count or block the PostHog proxy" do
      400.times { get "/ingest/not-allowed", headers: visitor("203.0.113.7") }
      expect(response).to have_http_status(:forbidden)

      get "/up", headers: visitor("203.0.113.7")
      expect(response).to have_http_status(:ok)

      exhaust(visitor("203.0.113.7"))
      get "/ingest/not-allowed", headers: visitor("203.0.113.7")
      expect(response).to have_http_status(:forbidden)
    end

    it "counts paths that only look like exempt ones" do
      exhaust(visitor("203.0.113.7"))

      ["/assets/anything", "/ingestion", "/ingest"].each do |path|
        get path, headers: visitor("203.0.113.7")

        expect(response).to have_http_status(:too_many_requests), path
      end
    end
  end
end

# frozen_string_literal: true

module MemberImport
  # The people in the admin's Google Workspace, read once through the Admin
  # SDK Directory API. The grant is asked for only for the import: no refresh
  # token is requested, the access token is never stored, and it is revoked
  # as soon as the list is read.
  #
  # It uses Olli's Google sign-in client (GOOGLE_CLIENT_ID and
  # GOOGLE_CLIENT_SECRET). GOOGLE_DIRECTORY_REDIRECT_URI must be one of that
  # client's authorized redirect URIs, the Admin SDK API must be on in its
  # Google Cloud project, and the scope below must be on its consent screen.
  # https://developers.google.com/admin-sdk/directory/reference/rest/v1/users/list
  class GoogleDirectory
    SCOPE = "https://www.googleapis.com/auth/admin.directory.user.readonly"
    AUTHORIZE_URL = "https://accounts.google.com/o/oauth2/v2/auth"
    TOKEN_URL = "https://oauth2.googleapis.com/token"
    REVOKE_URL = "https://oauth2.googleapis.com/revoke"
    USERS_URL = "https://admin.googleapis.com/admin/directory/v1/users"
    PAGE_SIZE = 500
    UNREADABLE = "Google didn't return the directory. Try again."

    def self.configured?
      %w[GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET GOOGLE_DIRECTORY_REDIRECT_URI].all? { |name| ENV[name].present? }
    end

    def self.authorize_url(state)
      params = { client_id: ENV.fetch("GOOGLE_CLIENT_ID"), redirect_uri: ENV.fetch("GOOGLE_DIRECTORY_REDIRECT_URI"),
                 response_type: "code", scope: SCOPE, access_type: "online", prompt: "select_account",
                 include_granted_scopes: "false", state: state }
      "#{AUTHORIZE_URL}?#{params.to_query}"
    end

    def initialize(code)
      @code = code
    end

    def call
      token = exchange_code
      begin
        read_users(token)
      ensure
        revoke(token)
      end
    end

    private

    def exchange_code
      data = Social::Http.post(TOKEN_URL, code: @code, grant_type: "authorization_code",
                                          client_id: ENV.fetch("GOOGLE_CLIENT_ID"),
                                          client_secret: ENV.fetch("GOOGLE_CLIENT_SECRET"),
                                          redirect_uri: ENV.fetch("GOOGLE_DIRECTORY_REDIRECT_URI"))
      unless data.fetch("scope", "").split.include?(SCOPE)
        raise Directory::Error, "Google didn't allow reading the directory. Try again and tick the permission."
      end

      data.fetch("access_token")
    rescue Faraday::Error, JSON::ParserError, KeyError
      raise Directory::Error, "Google didn't complete the sign-in. Try again."
    end

    # Only a Google Workspace admin sees the full directory with each
    # account's status. Anyone else in the organization sees its public
    # directory, which leaves out suspended accounts.
    def read_users(token)
      read_view(token, "admin_view")
    rescue Faraday::ForbiddenError
      read_public_directory(token)
    rescue Faraday::Error, JSON::ParserError
      raise Directory::Error, UNREADABLE
    end

    def read_public_directory(token)
      read_view(token, "domain_public")
    rescue Faraday::ForbiddenError
      raise Directory::Error, "Your Google account can't read your organization's directory. " \
                              "Ask a Google Workspace admin to import, or to share the directory."
    rescue Faraday::Error, JSON::ParserError
      raise Directory::Error, UNREADABLE
    end

    def read_view(token, view)
      tally = Directory::Tally.new
      connection = Social::Http.connection(headers: { "Authorization" => "Bearer #{token}" })
      page_token = nil

      loop do
        page = Social::Http.parse(connection.get(USERS_URL, { customer: "my_customer", maxResults: PAGE_SIZE,
                                                              orderBy: "email", projection: "basic",
                                                              viewType: view, pageToken: page_token }.compact))
        page.fetch("users", []).each do |user|
          return tally.result("google", truncated: true) if tally.full?

          add(tally, user)
        end
        page_token = page["nextPageToken"].presence
        break unless page_token
      end

      tally.result("google")
    end

    def add(tally, user)
      return tally.skip("suspended") if user["suspended"]
      return tally.skip("archived") if user["archived"]

      tally.add(email: user["primaryEmail"], name: user.dig("name", "fullName"), photo_url: user["thumbnailPhotoUrl"])
    end

    def revoke(token)
      Social::Http.post(REVOKE_URL, token: token)
    rescue Faraday::Error, JSON::ParserError => e
      Rails.logger.warn("[MemberImport::GoogleDirectory] Token not revoked: #{e.class}")
    end
  end
end

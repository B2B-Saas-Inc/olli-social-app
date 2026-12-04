module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_user

    def connect
      self.current_user = find_verified_user
    end

    private

    # Accepts the sign-in tokens the HTTP API accepts. UserDecoder is what
    # devise-jwt runs on a request, so signature, expiry, scope, audience and
    # JwtDenylist are checked alike. It does not look at the account itself;
    # over HTTP, Devise and ApplicationController#reject_disabled_user! do.
    def find_verified_user
      token = request.params[:token] || request.headers["Authorization"]&.split(" ")&.last
      reject_unauthorized_connection unless token

      aud = Warden::JWTAuth::EnvHelper.aud_header(request.env)
      user = Warden::JWTAuth::UserDecoder.new.call(token, :user, aud)
      reject_unauthorized_connection if user.disabled_at.present? || !user.active_for_authentication?

      user
    rescue JWT::DecodeError
      reject_unauthorized_connection
    end
  end
end

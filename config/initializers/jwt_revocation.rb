# frozen_string_literal: true

# devise-jwt revokes the bearer token of a sign-out request in middleware, after
# the controller has answered, and rescues only an expired one. A value that does
# not decode (not a JWT, an API key, signed with another secret) signs nobody in,
# so there is nothing to revoke, but the error would turn the sign-out into a 500.
module SkipUndecodableTokenRevocation
  def call(token)
    super
  rescue JWT::DecodeError
    nil
  end
end

Warden::JWTAuth::TokenRevoker.prepend(SkipUndecodableTokenRevocation)

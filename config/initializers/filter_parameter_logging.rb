Rails.application.config.filter_parameters += %i[
  passw secret token _key crypt salt certificate otp ssn
  access_token refresh_token encrypted api_key stripe
  text hub.verify_token entry
  authorization credit_card card_number cvv cvc
  widget_session_id identity_hash code_verifier
]

# The one-time code of agent sign-in (POST /oauth/token). Matched whole, so
# that names such as country_code stay readable.
Rails.application.config.filter_parameters << /\Acode\z/

# Support requests pass through the /ingest proxy. What a customer wrote, and who
# they are, stays out of the logs. widget_session_id marks them, or, with identity
# verification, identity_distinct_id. Rails runs the same filters on single values,
# such as SQL binds, with no params to look at.
Rails.application.config.filter_parameters << lambda do |key, value, params|
  support = params&.key?("widget_session_id") || params&.key?("identity_distinct_id")
  value.replace("[FILTERED]") if support && %w[message name email].include?(key) && value.is_a?(String)
end

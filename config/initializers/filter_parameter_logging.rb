Rails.application.config.filter_parameters += %i[
  passw secret token _key crypt salt certificate otp ssn
  access_token refresh_token encrypted api_key stripe
  authorization credit_card card_number cvv cvc
  widget_session_id
]

# Support requests pass through the /ingest proxy. What a customer wrote, and who
# they are, stays out of the logs. widget_session_id marks them. Rails runs the
# same filters on single values, such as SQL binds, with no params to look at.
Rails.application.config.filter_parameters << lambda do |key, value, params|
  value.replace("[FILTERED]") if params&.key?("widget_session_id") && %w[message name email].include?(key) &&
                                 value.is_a?(String)
end

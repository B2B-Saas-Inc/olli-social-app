Rails.application.config.filter_parameters += %i[
  passw secret token _key crypt salt certificate otp ssn
  access_token refresh_token encrypted api_key stripe
  authorization credit_card card_number cvv cvc
]

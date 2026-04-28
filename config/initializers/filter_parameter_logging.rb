# frozen_string_literal: true

Rails.application.config.filter_parameters += [
:passw, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn,
:access_token, :refresh_token, :encrypted, :api_key, :stripe
]


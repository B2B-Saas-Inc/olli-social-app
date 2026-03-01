
# frozen_string_literal: true
module Linkedin
class ApiClient
BASE_URL = "https://api.linkedin.com"

def initialize(integration)  
  @integration = integration  
end

def get(path, params: {}, headers: {})  
  request(:get, path, params: params, headers: headers)  
end

def post(path, body: {}, headers: {})  
  request(:post, path, body: body, headers: headers)  
end

def delete(path, headers: {})  
  request(:delete, path, headers: headers)  
end

private

def request(method, path, params: {}, body: {}, headers: {})  
  ensure_valid_token!

  response = connection.public_send(method, path) do |req|  
    req.params = params if params.any?  
    req.body = body.to_json if body.any? && method != :get  
    req.headers.merge!(headers) if headers.any?  
  end

  JSON.parse(response.body)  
rescue Faraday::UnauthorizedError  
  refresh_and_retry!(method, path, params: params, body: body, headers: headers)  
end

def refresh_and_retry!(method, path, params: {}, body: {}, headers: {})  
  Linkedin::OAuthService.new.refresh_token(@integration)  
  @connection = nil # Reset connection with new token

  response = connection.public_send(method, path) do |req|  
    req.params = params if params.any?  
    req.body = body.to_json if body.any? && method != :get  
    req.headers.merge!(headers) if headers.any?  
  end

  JSON.parse(response.body)  
end

def ensure_valid_token!  
  return unless @integration.token_expires_soon?

  Linkedin::OAuthService.new.refresh_token(@integration)  
  @integration.reload  
  @connection = nil  
end

def connection  
  @connection ||= Faraday.new(url: BASE_URL) do |conn|  
    conn.request :json  
    conn.response :raise_error  
    conn.headers["Authorization"] = "Bearer #{@integration.access_token}"  
    conn.headers["Content-Type"] = "application/json"  
    conn.headers["X-Restli-Protocol-Version"] = "2.0.0"  
    conn.headers["LinkedIn-Version"] = 1.month.ago.strftime("%Y%m")  
    conn.adapter Faraday.default_adapter  
  end  
end  
end
end

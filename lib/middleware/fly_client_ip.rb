# frozen_string_literal: true

require "ipaddr"

# Makes request.remote_ip the visitor's address in production. Fly Proxy ends
# X-Forwarded-For with the app's own public address, so Rails reads every
# visitor as that one address; Fly puts the visitor's in Fly-Client-IP.
#
# Only remote_ip changes: REMOTE_ADDR, X-Forwarded-For and request.ip are left
# as they arrived. Without a usable Fly-Client-IP (local runs, health checks),
# Rails works the address out as before.
#
# TRUST: this believes the header. That is safe only while every request comes
# through Fly Proxy and the proxy replaces a Fly-Client-IP the client sent,
# which Fly's docs do not promise. A caller that reaches the app some other way,
# such as over the private network, can name any address.
class FlyClientIp
  def initialize(app)
    @app = app
  end

  def call(env)
    address = single_address(env["HTTP_FLY_CLIENT_IP"])
    env["action_dispatch.remote_ip"] = address if address

    @app.call(env)
  end

  private

  # The header's value if it is exactly one IP address, else nil. IPAddr would
  # also take a netmask or an IPv6 zone, neither of which a visitor has.
  def single_address(value)
    return if value.nil? || value.b.match?(%r{[/%]})

    IPAddr.new(value)
    value
  rescue ArgumentError # IPAddr::Error, or bytes that are not text
    nil
  end
end

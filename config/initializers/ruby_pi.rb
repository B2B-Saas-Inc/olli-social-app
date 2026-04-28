# Explicitly require ruby-pi gem so RubyPi:: constants are available
# before Rails eager-loads app/services/ai/
#
# Bundler auto-require converts gem name hyphens to "/" (ruby-pi -> ruby/pi),
# which doesn't match the gem's actual require path "ruby_pi".
require "ruby_pi"

# frozen_string_literal: true

# ENCRYPTION_KEY encrypts OAuth and social account tokens at rest. Only
# development and test may run without it, on a placeholder that is public.
unless Rails.env.local? || ENV["ENCRYPTION_KEY"].to_s.bytesize >= 32
  raise "ENCRYPTION_KEY must be set to at least 32 bytes. " \
        "Generate one with: ruby -rsecurerandom -e 'puts SecureRandom.hex(32)'. " \
        "Changing an existing key makes stored tokens unreadable."
end

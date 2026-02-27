
Global encryption key for attr_encrypted
Must be a 32-byte hex string (64 hex characters)
AttrEncrypted::Encryptor.default_options[:algorithm] = "aes-256-gcm"

The key is loaded per-model from ENV["ENCRYPTION_KEY"]
See Integration model for usage example

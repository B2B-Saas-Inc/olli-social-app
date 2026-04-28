# frozen_string_literal: true

require "pagy/extras/metadata"
require "pagy/extras/overflow"

Pagy::DEFAULT[:limit] = 25
Pagy::DEFAULT[:max_limit] = 100
Pagy::DEFAULT[:overflow] = :last_page

# Metadata keys returned in API responses
Pagy::DEFAULT[:metadata] = [:page, :limit, :count, :pages]

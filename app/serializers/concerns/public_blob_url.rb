# frozen_string_literal: true

# The link to a stored file that serializers hand to browsers.
module PublicBlobUrl
  # Nil without a file.
  def self.for(attachment)
    return unless attachment.attached?

    # The mailer options hold the API's public host; the controller ones are not set anywhere.
    Rails.application.routes.url_helpers.rails_blob_url(
      attachment, **Rails.application.config.action_mailer.default_url_options
    )
  end
end

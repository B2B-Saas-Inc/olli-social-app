# frozen_string_literal: true

module CompanyInbox
  # Wake an authenticated API reconciliation. Never persist callback bodies,
  # enqueue customer text, or treat webhook fields as conversation history.
  class MetaWebhook
    MAX_BYTES = 512 * 1024

    def call(env)
      req = Rack::Request.new(env)
      if req.get?
        token = ENV["COMPANY_DM_META_VERIFY_TOKEN"].presence
        valid = token && req.GET["hub.mode"] == "subscribe" &&
                ActiveSupport::SecurityUtils.secure_compare(token, req.GET["hub.verify_token"].to_s)
        return response(valid ? 200 : 403, valid ? req.GET["hub.challenge"].to_s : "")
      end
      raw = req.body.read(MAX_BYTES + 1)
      return response(413) if raw.bytesize > MAX_BYTES

      secret = ENV["FACEBOOK_APP_SECRET"].presence
      return response(403) unless secret

      mac = "sha256=#{OpenSSL::HMAC.hexdigest("SHA256", secret, raw)}"
      return response(403) unless ActiveSupport::SecurityUtils.secure_compare(mac, env["HTTP_X_HUB_SIGNATURE_256"].to_s)

      body = JSON.parse(raw)
      platform = { "page" => "facebook", "instagram" => "instagram" }[body.fetch("object")]
      return response(200) unless platform

      owners = body.fetch("entry").filter_map do |entry|
        owner = entry["id"]
        owner if owner.is_a?(String) && Array(entry["messaging"]).any? do |event|
          event.dig("message", "mid").present? && event.dig("recipient", "id") == owner
        end
      end
      CompanyMailbox.where(platform: platform, external_id: owners.uniq).find_each do |box|
        CompanyInboxSyncJob.perform_later(box.id) if box.enabled? && !box.retry_at&.future?
      end
      CommentCampaigns::Intake.webhook(platform, body.fetch("entry"))
      response(200)
    rescue JSON::ParserError, KeyError, TypeError, NoMethodError
      response(400)
    end

    private

    def response(status, body = "")
      [status, { "content-type" => "text/plain", "cache-control" => "no-store" }, [body]]
    end
  end
end

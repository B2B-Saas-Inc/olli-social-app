# frozen_string_literal: true

module BioPages
  # What happens when a visitor sends the form: checked, saved once per email
  # address, and queued for the webhook. Someone who signs up again gets the same
  # thank-you as the first time, so the form can't be used to find out who is on
  # a list. A hidden field only a script fills in drops those quietly.
  class SignupIntake
    Result = Struct.new(:outcome, :errors, keyword_init: true)

    def initialize(page)
      @page = page
    end

    # params: the submitted fields. outcome: :saved, :duplicate, :ignored,
    # :invalid (errors says why) or :full.
    def call(params)
      return Result.new(outcome: :ignored) if text(params["website"]).present?
      return Result.new(outcome: :full) if @page.signups.count >= BioSignup::MAX_PER_PAGE

      signup = @page.signups.build(workspace_id: @page.workspace_id, name: text(params["name"]), email: text(params["email"]))
      return Result.new(outcome: :invalid, errors: signup.errors.full_messages) unless signup.valid?

      signup.webhook_status = "pending" if @page.signup_form.webhook_url
      signup.save!
      SignupWebhookJob.perform_later(signup.id) if signup.webhook_status
      Result.new(outcome: :saved)
    rescue ActiveRecord::RecordNotUnique
      Result.new(outcome: :duplicate)
    end

    private

    # A nested or repeated field is not a name or an address.
    def text(value)
      value.is_a?(String) ? value : ""
    end
  end
end

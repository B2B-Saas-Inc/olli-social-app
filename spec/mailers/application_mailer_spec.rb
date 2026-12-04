# frozen_string_literal: true

require "rails_helper"

RSpec.describe ApplicationMailer do
  mailers = Rails.root.glob("app/mailers/*.rb").map { |path| path.basename(".rb").to_s.camelize.constantize }

  # A mailer action without templates only fails once its delivery job runs.
  describe "templates" do
    (mailers - [described_class]).each do |mailer|
      mailer.action_methods.sort.each do |action|
        it "exist in HTML and text for #{mailer}##{action}" do
          formats = mailer.new.lookup_context.find_all(action, [mailer.mailer_name]).map(&:format)

          expect(formats).to include(:html, :text)
        end
      end
    end
  end
end

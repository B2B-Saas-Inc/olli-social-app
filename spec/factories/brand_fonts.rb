# frozen_string_literal: true

FactoryBot.define do
  factory :brand_font do
    workspace
    family { "Acme Sans" }
    weight { 400 }
    style { "normal" }
    file_format { "ttf" }
    after(:build) do |font|
      font.file.attach(io: Rails.root.join("spec/fixtures/files/brand_font.ttf").open, filename: font.filename,
                       content_type: font.content_type, identify: false)
    end
  end
end

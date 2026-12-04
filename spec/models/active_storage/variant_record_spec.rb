# frozen_string_literal: true

require "rails_helper"

# A tracked variant attaches its output to an ActiveStorage::VariantRecord, so
# the record's primary key has to fit active_storage_attachments.record_id
# (uuid). The image transformation is stubbed, so no libvips is needed.
RSpec.describe ActiveStorage::VariantRecord, type: :model do
  let(:blob) do
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new("original"), filename: "original.png",
                                           content_type: "image/png", identify: false)
  end
  let(:variant) { blob.variant(resize_to_limit: [100, 100]) }

  before do
    allow(variant.variation).to receive(:transform).and_yield(StringIO.new("resized"))
  end

  it "saves the image attachment of a processed variant" do
    variant.processed

    record = blob.variant_records.sole
    attachment = ActiveStorage::Attachment.find_by!(record_type: described_class.name, name: "image")
    expect(attachment.record_id).to eq(record.id)
    expect(record.reload.image.filename.to_s).to eq("original.png")
  end
end

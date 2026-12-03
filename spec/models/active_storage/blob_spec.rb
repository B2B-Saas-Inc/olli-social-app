# frozen_string_literal: true

require "rails_helper"

# active_storage_attachments.record_id has to hold both the uuid ids of
# application records and the bigint id of a blob, because a blob's
# preview_image attaches to the blob itself. No previewer or analyzer runs here,
# so libvips, poppler and ffmpeg are not needed.
RSpec.describe ActiveStorage::Blob, type: :model do
  def file(content, filename, content_type)
    { io: StringIO.new(content), filename: filename, content_type: content_type, identify: false }
  end

  let(:blob) { described_class.create_and_upload!(**file("%PDF-1.4", "report.pdf", "application/pdf")) }

  it "saves a preview image" do
    blob.preview_image.attach(file("preview", "report.png", "image/png"))

    found = described_class.with_attached_preview_image.find(blob.id)
    expect(found.preview_image.download).to eq("preview")
    expect(found.preview_image.attachment.record).to eq(blob)
  end

  it "resolves attachments on uuid-keyed records alongside blob previews" do
    blob.preview_image.attach(file("preview", "report.png", "image/png"))
    workspace = create(:workspace)
    workspace.logo_attachment.attach(file("logo", "logo.png", "image/png"))

    found = Workspace.with_attached_logo_attachment.find(workspace.id)
    expect(found.logo_attachment.download).to eq("logo")

    records = ActiveStorage::Attachment.includes(:record).map(&:record)
    expect(records).to contain_exactly(blob, workspace)
  end
end

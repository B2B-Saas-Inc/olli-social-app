# frozen_string_literal: true

module SocialHelpers
  def member_of(workspace, role: :member)
    user = create(:user)
    create(:workspace_membership, user: user, workspace: workspace, role: role, status: :active)
    user
  end

  def video_asset(workspace, user, content_type: "video/mp4", bytes: 100.kilobytes)
    asset = workspace.assets.create!(name: "clip", asset_type: :video, uploaded_by_id: user.id)
    asset.file.attach(io: StringIO.new("v".b * bytes), filename: "clip.mp4", content_type: content_type, identify: false)
    asset
  end

  def image_asset(workspace, user, content_type: "image/jpeg")
    asset = workspace.assets.create!(name: "photo", asset_type: :image, uploaded_by_id: user.id)
    asset.file.attach(io: StringIO.new("\xFF\xD8\xFF\xE0fake".b), filename: "photo.#{content_type.split("/").last}",
                      content_type: content_type, identify: false)
    asset
  end

  def json_headers
    { "Content-Type" => "application/json" }
  end
end

RSpec.configure do |config|
  config.include SocialHelpers
end

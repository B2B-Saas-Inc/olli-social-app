class UserSerializer
  include JSONAPI::Serializer

  attributes :email, :display_name, :photo_url, :superadmin, :job_title, :created_at, :updated_at

  # This serializer also describes other people, as campaign creators, workspace
  # owners and uploaders, so only a person's own profile asks for these.
  attribute :ai_instructions, if: proc { |_user, params| params[:own_profile] }

  attribute :confirmed do |user|
    user.confirmed_at.present?
  end

  attribute :full_name do |user|
    user.full_name
  end
end

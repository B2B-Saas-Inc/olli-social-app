class UserSerializer
include JSONAPI::Serializer

attributes :email, :display_name, :photo_url, :superadmin, :created_at, :updated_at

attribute :confirmed do |user|
user.confirmed_at.present?
end

attribute :full_name do |user|
user.full_name
end
end


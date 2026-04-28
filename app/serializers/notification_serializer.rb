# frozen_string_literal: true

class NotificationSerializer
include JSONAPI::Serializer

attributes :notification_type, :title, :body, :read_at, :data, :created_at

attribute :read do |notification|
notification.read?
end
end


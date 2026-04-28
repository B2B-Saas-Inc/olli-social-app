# frozen_string_literal: true

class WorkspaceInvitationSerializer
include JSONAPI::Serializer

attributes :email, :role, :token, :expires_at, :accepted_at, :created_at

attribute :expired do |invitation|
invitation.expired?
end

attribute :inviter_name do |invitation|
invitation.inviter&.full_name
end
end


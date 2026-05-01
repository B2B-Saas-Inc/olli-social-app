class SupportTicketMessageSerializer
  include JSONAPI::Serializer

  attributes :body, :created_at

  belongs_to :user, serializer: UserSerializer
end

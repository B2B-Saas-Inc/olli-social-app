class SupportTicketSerializer
  include JSONAPI::Serializer

  attributes :subject, :status, :created_at, :updated_at

  attribute :message_count do |ticket|
    ticket.support_ticket_messages.count
  end

  belongs_to :user, serializer: UserSerializer

  has_many :messages, serializer: SupportTicketMessageSerializer,
                      record_type: :support_ticket_message,
                      object_method_name: :support_ticket_messages,
                      id_method_name: :support_ticket_message_ids
end

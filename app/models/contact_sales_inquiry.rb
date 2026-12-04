# frozen_string_literal: true

# A contact sales form submission. It is not stored: it is checked and emailed.
# The endpoint is public and the address becomes the email's reply_to, so
# anything that is not exactly one address is refused.
class ContactSalesInquiry
  include ActiveModel::Model

  FIELDS = %i[name company email user_count message].freeze
  SINGLE_LINE = { without: /[[:cntrl:]]/, message: "must be a single line" }.freeze

  attr_accessor(*FIELDS)

  validates :name, presence: true, length: { maximum: 100 }, format: SINGLE_LINE
  validates :company, length: { maximum: 150 }, format: SINGLE_LINE
  validates :email, presence: true, length: { maximum: 254 },
                    format: { with: URI::MailTo::EMAIL_REGEXP, allow_blank: true }
  validates :user_count, numericality: { only_integer: true, in: 0..9_999_999 }, allow_blank: true
  validates :message, length: { maximum: 5000 }

  def initialize(attributes = {})
    given = attributes.to_h.symbolize_keys
    super(FIELDS.index_with { |field| given[field].to_s.strip })
  end

  def to_h
    FIELDS.index_with { |field| public_send(field) }
  end
end

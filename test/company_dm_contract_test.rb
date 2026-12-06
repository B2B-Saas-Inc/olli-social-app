require "minitest/autorun"
require_relative "../app/services/company_inbox/envelope"

class CompanyDmContractTest < Minitest::Test
  def parse(sender, recipients, page = "12")
    event = { "id" => "m1", "created_time" => "2026-12-01T12:00:00Z", "from" => { "id" => sender },
              "to" => { "data" => recipients.map { |id| { "id" => id } } }, "message" => "hello" }
    CompanyInbox::Envelope.meta(event, page)
  end

  def test_only_direct_messages_to_or_from_the_selected_page
    assert_nil parse("34", ["56"])
    assert_nil parse("12", %w[34 56])
    assert_nil parse("12", ["12"])
    assert_nil parse("34", %w[12 56])
    inbound = parse("34", ["12"])
    outbound = parse("12", ["34"])
    assert_equal %w[34 inbound hello], inbound.values_at(:peer, :direction, :text)
    assert_equal %w[34 outbound], outbound.values_at(:peer, :direction)
  end
end

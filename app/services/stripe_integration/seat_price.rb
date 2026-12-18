# frozen_string_literal: true

module StripeIntegration
  # How a Stripe price charges for seats. The Team price is graduated: a flat
  # amount for the seats the plan includes, then a price per seat. A Stripe
  # price's amounts never change once it exists, so what is read is cached.
  # https://docs.stripe.com/products-prices/pricing-models#graduated-pricing
  class SeatPrice
    Tier = Data.define(:up_to, :unit_cents, :flat_cents)

    CACHE_TTL = 12.hours

    attr_reader :currency, :interval, :tiers

    # nil when the price can't be read, so that a page showing prices still
    # loads when Stripe doesn't answer.
    def self.for(price_id)
      return if price_id.blank?

      attributes = Rails.cache.fetch("stripe_seat_price:#{price_id}", expires_in: CACHE_TTL) do
        read(price_id)
      end
      new(**attributes.symbolize_keys)
    rescue ::Stripe::StripeError => e
      Rails.logger.warn("[StripeBilling] Could not read price #{price_id}: #{e.message}")
      nil
    end

    def self.read(price_id)
      price = ::Stripe::Price.retrieve({ id: price_id, expand: ["tiers"] })
      tiers =
        if price[:billing_scheme] == "tiered"
          price[:tiers].map do |t|
            { up_to: t[:up_to], unit_cents: cents(t[:unit_amount], t[:unit_amount_decimal]),
              flat_cents: t[:flat_amount].to_i }
          end
        else
          [{ up_to: nil, unit_cents: cents(price[:unit_amount], price[:unit_amount_decimal]), flat_cents: 0 }]
        end
      { currency: price[:currency], interval: price[:recurring]&.[](:interval), tiers: tiers }
    end

    def self.cents(amount, decimal)
      amount || decimal&.to_d&.round.to_i
    end

    def initialize(currency:, interval:, tiers:)
      @currency = currency
      @interval = interval
      @tiers = tiers.map { |t| Tier.new(**t.symbolize_keys) }
    end

    # Seats the first tier's flat amount pays for, when it has one.
    def included_seats
      first = tiers.first
      first.up_to if first&.flat_cents&.positive? && first.unit_cents.zero?
    end

    # What the seat that brings the subscription to +quantity+ costs.
    def seat_cents(quantity)
      tier = tiers.find { |t| t.up_to.nil? || quantity <= t.up_to } || tiers.last
      tier&.unit_cents.to_i
    end

    # What each seat beyond those included costs.
    def extra_seat_cents
      tiers.last&.unit_cents.to_i
    end

    def as_json(*)
      { currency: currency, interval: interval, included_seats: included_seats,
        extra_seat_cents: extra_seat_cents }
    end
  end
end

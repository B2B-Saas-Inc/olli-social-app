# frozen_string_literal: true

module Agents
  # What one agent run has spent, estimated from token counts with the same
  # per-provider rates as Ai::BaseService. #check! stops the run before a call
  # once it has reached +limit_usd+. Shared across the threads a run's tools
  # use.
  class Meter
    attr_reader :limit_usd

    def initialize(limit_usd:)
      @limit_usd = limit_usd.to_d
      @lock = Mutex.new
      @cost = 0.to_d
      @input_tokens = 0
      @output_tokens = 0
    end

    def check!
      raise BudgetExceeded, "This run reached its spending limit of $#{limit_usd.round(2)}." if cost_usd >= limit_usd
    end

    def charge!(provider:, input_tokens:, output_tokens:)
      input = input_tokens.to_i
      output = output_tokens.to_i
      add(cost: self.class.estimate_usd(provider: provider, input_tokens: input, output_tokens: output),
          input_tokens: input, output_tokens: output)
    end

    # Adds what a child run spent, so a run's limit covers the work it hands off.
    def charge_usd!(usd)
      add(cost: usd.to_d)
    end

    def cost_usd
      @lock.synchronize { @cost }
    end

    def input_tokens
      @lock.synchronize { @input_tokens }
    end

    def output_tokens
      @lock.synchronize { @output_tokens }
    end

    # Unknown providers are charged at the dearest known rate.
    def self.estimate_usd(provider:, input_tokens:, output_tokens:)
      configs = Ai::BaseService::PROVIDER_CONFIGS
      config = configs[provider.to_s.to_sym] || configs.values.max_by { |c| c[:output_cost_per_1k] }
      cents = ((input_tokens.to_i / 1000.0) * config[:input_cost_per_1k]) +
              ((output_tokens.to_i / 1000.0) * config[:output_cost_per_1k])
      (cents / 100.0).to_d.round(6)
    end

    private

    def add(cost:, input_tokens: 0, output_tokens: 0)
      @lock.synchronize do
        @cost += cost
        @input_tokens += input_tokens
        @output_tokens += output_tokens
      end
    end
  end
end

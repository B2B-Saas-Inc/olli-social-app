# frozen_string_literal: true

module Agents
  # Keeps an untested version of a writer prompt away from the writers.
  #
  # Releasing a prompt in PostHog (moving its label) used to reach the agents
  # within minutes. For the gated prompts a released version is now served only
  # once an offline eval of it has passed or a person has accepted it (see
  # PromptEval, Agents::OfflineEval). Until then the agents keep the version
  # approved most recently, or the code's default when none was.
  module PromptGate
    module_function

    def gated?(name)
      prompt_names.include?(name.to_s)
    end

    def prompt_names
      Platforms.supported.map { |platform| Platforms.spec(platform).prompt_name }
    end

    # The prompt the agents may use, given the released one
    # ({ "template", "version" }). Yields a version number to fetch that
    # version; returns nil to fall back to the code's default.
    def serve(name, released)
      return released unless released && gated?(name)
      return released if approved?(name, released["version"])

      version = fallback_version(name)
      version && yield(version)
    end

    # Whether +version+ may reach the agents.
    def approved?(name, version)
      PromptEval.for_prompt(name).approved.exists?(version: version)
    end

    # The version approved most recently. Nil means the code's default.
    def fallback_version(name)
      PromptEval.for_prompt(name).approved
                .order(Arel.sql("COALESCE(accepted_at, finished_at) DESC NULLS LAST"))
                .first&.version
    end
  end
end

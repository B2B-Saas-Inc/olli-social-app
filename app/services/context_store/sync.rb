# frozen_string_literal: true

module ContextStore
  # Mirrors the workspace's AI settings into the context store: brand voice,
  # company instructions, blocked words, spellings, and each member's own
  # instructions. Each setting is one entry; a changed setting supersedes its
  # entry and a cleared one retires it. Running it again changes nothing.
  class Sync
    def initialize(workspace)
      @workspace = workspace
    end

    def call
      settings = @workspace.settings.to_h
      put("settings.brand_voice", "voice", "Brand voice", settings["brand_voice"].to_s)
      put("settings.ai_instructions", "rule", "Company instructions", settings["ai_instructions"].to_s)
      put("settings.brand_block_list", "rule", "Words never to use", blocked_words(settings["brand_block_list"]))
      put("settings.common_misspellings", "rule", "Spellings", spellings(settings["common_misspellings"]))
      members.each do |user|
        put("user.ai_instructions", "rule", "#{user.full_name}'s instructions",
            user.ai_instructions.to_s, author: user)
      end
      retire_departed_members
    end

    private

    def put(ref, kind, title, body, author: nil)
      if body.strip.blank?
        live(ref, author).each { |entry| ContextStore.retire(entry, by: :system, reason: "cleared in settings") }
      else
        ContextStore.add(workspace: @workspace, kind: kind, title: title, body: body, author: author,
                         source_type: "setting", source_ref: ref, by: :system)
      end
    end

    def live(ref, author)
      @workspace.context_entries.current.where(source_type: "setting", source_ref: ref, author_id: author&.id)
    end

    def blocked_words(list)
      words = Array(list).map(&:to_s).map(&:strip).compact_blank
      words.any? ? "Never use these words or phrases: #{words.join(", ")}." : ""
    end

    def spellings(list)
      pairs = Array(list).filter_map do |pair|
        pair = pair.to_h.stringify_keys
        "#{pair["wrong"]} → #{pair["correct"]}" if pair["wrong"].present? && pair["correct"].present?
      end
      pairs.any? ? "Always spell these correctly (wrong → right): #{pairs.join("; ")}." : ""
    end

    def members
      User.where(id: WorkspaceMembership.active_members.where(workspace_id: @workspace.id).select(:user_id))
    end

    # A member's instructions leave with them.
    def retire_departed_members
      @workspace.context_entries.current.where(source_type: "setting", source_ref: "user.ai_instructions")
                .where.not(author_id: members.select(:id))
                .find_each { |entry| ContextStore.retire(entry, by: :system, reason: "no longer a member") }
    end
  end
end

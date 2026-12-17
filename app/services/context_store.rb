# frozen_string_literal: true

# The workspace's shared context for its agents (see ContextEntry). Every
# change goes through here so the rules hold in one place:
#
# - An entry that says what a current entry already says is not added twice.
# - An entry from the same source (a setting, an author's voice card)
#   supersedes the one before it.
# - People and settings add entries that apply at once. An agent's facts,
#   rules, products and audiences wait for a person's approval; its voice
#   cards and insights apply at once and can be retired.
# - An agent's entry that Jev finds repeats a current one is dropped, and one
#   that contradicts a current one waits for approval.
#
# +by+ is a User, an AgentRun or :system (settings sync, upkeep).
module ContextStore
  # Kinds an agent may add only as proposals.
  NEEDS_APPROVAL_FROM_AGENTS = %w[fact rule product audience].freeze
  OPTIONS = %i[source_type title author source_ref confidence expires_at replaces].freeze

  # The entry would not be added; +message+ says why, for a person or an agent.
  class Refused < StandardError; end

  module_function

  # +options+: source_type (required), title, author, source_ref, confidence,
  # expires_at, and replaces (the entry this one supersedes, when it is not
  # the live entry from the same source_ref).
  def add(workspace:, kind:, body:, by:, **options)
    options.assert_valid_keys(*OPTIONS)
    attributes = {
      workspace: workspace, kind: kind.to_s, title: options[:title].presence&.truncate(200), body: body.to_s.strip,
      author: options[:author], source_type: options.fetch(:source_type).to_s, source_ref: options[:source_ref],
      confidence: options[:confidence], expires_at: options[:expires_at]
    }
    repeated = current_duplicate(attributes)
    return repeated if repeated

    status, note = screen(attributes, by)
    return status if status.is_a?(ContextEntry)

    attributes = attributes.merge(status: status, **Journal.actor_attributes(by))
    create(attributes, replaces: options[:replaces], by: by, note: note)
  end

  # A changed version of +entry+, which it supersedes.
  def revise(entry, body:, by:, title: entry.title)
    raise Refused, "Change this in Company settings." if entry.from_setting?
    raise Refused, "Only a current entry can be changed." unless entry.status.in?(%w[active proposed])

    add(workspace: entry.workspace, kind: entry.kind, title: title, body: body, author: entry.author,
        source_type: by.is_a?(User) ? "user" : entry.source_type, source_ref: entry.source_ref,
        replaces: entry, by: by)
  end

  def approve(entry, by:)
    raise Refused, "Only a proposed entry can be approved." unless entry.status == "proposed"

    ContextEntry.transaction do
      entry.update!(status: "active", approved_by: by, approved_at: Time.current)
      retire_superseded(entry, by: by)
      Journal.log(entry, "approved", by)
    end
    entry
  end

  def reject(entry, by:, note: nil)
    raise Refused, "Only a proposed entry can be rejected." unless entry.status == "proposed"

    ContextEntry.transaction do
      entry.update!(status: "rejected", retired_at: Time.current, retired_reason: note.presence || "rejected")
      Journal.log(entry, "rejected", by, note: note)
    end
    entry
  end

  def retire(entry, by:, reason:)
    return entry if entry.status.in?(%w[retired rejected])

    ContextEntry.transaction do
      entry.update!(status: "retired", retired_at: Time.current, retired_reason: reason)
      Journal.log(entry, "retired", by, note: reason)
    end
    entry
  end

  # --- internals ---------------------------------------------------------------

  def current_duplicate(attributes)
    fingerprint = ContextEntry.fingerprint_for(kind: attributes[:kind], body: attributes[:body],
                                               author_id: attributes[:author]&.id)
    attributes[:workspace].context_entries.current.find_by(fingerprint: fingerprint)
  end

  # The new entry's status and a note; or, when Jev finds it repeats a
  # current entry, that entry instead of a status.
  def screen(attributes, by)
    status = initial_status(attributes[:kind], by)
    return [status, nil] unless by.is_a?(AgentRun)

    check = Hygiene.new(workspace: attributes[:workspace])
                   .check(kind: attributes[:kind], body: attributes[:body], author: attributes[:author])
    return [check.duplicate, nil] if check.duplicate
    return [status, nil] unless check.contradicts

    ["proposed", "May contradict: #{check.contradicts.title.presence || check.contradicts.body.truncate(80)}"]
  end

  def initial_status(kind, by)
    by.is_a?(AgentRun) && NEEDS_APPROVAL_FROM_AGENTS.include?(kind) ? "proposed" : "active"
  end

  def create(attributes, replaces:, by:, note:)
    ContextEntry.transaction do
      previous = replaces || previous_for(attributes)
      entry = ContextEntry.create!(attributes.merge(supersedes: previous))
      Journal.log(entry, entry.status == "proposed" ? "proposed" : "added", by, note: note)
      retire_superseded(entry, by: by) if entry.status == "active"
      entry
    end
  end

  # The current entry from the same source (a setting, an author's voice
  # card), which a new one replaces.
  def previous_for(attributes)
    return nil if attributes[:source_ref].blank?

    attributes[:workspace].context_entries.current
                          .where(source_ref: attributes[:source_ref], author_id: attributes[:author]&.id)
                          .order(created_at: :desc).first
  end

  def retire_superseded(entry, by:)
    previous = entry.supersedes
    return unless previous&.status.in?(%w[active proposed])

    previous.update!(status: "retired", retired_at: Time.current, retired_reason: "superseded")
    Journal.log(previous, "superseded", by, note: "Replaced by #{entry.id}")
  end
end

# frozen_string_literal: true

module MemberImport
  # The addresses an admin picked, sorted into those that can be invited and
  # those that cannot, with the reason. Anyone with a membership of the
  # workspace, active or not, is already a member: a deactivated one is
  # reactivated in the member list, not invited again.
  class Selection
    MAX = 500

    REASONS = {
      invalid: "Not a valid email address",
      member: "Already a member",
      invited: "Already invited"
    }.freeze

    Skipped = Data.define(:email, :reason)

    attr_reader :invitable, :skipped

    def initialize(workspace, emails)
      @workspace = workspace
      addresses = Array(emails).map { |email| email.to_s.strip.downcase }.compact_blank.uniq
      sort(addresses)
    end

    def as_json(*)
      { invitable: invitable,
        skipped: skipped.map { |entry| { email: entry.email, reason: REASONS.fetch(entry.reason) } } }
    end

    private

    def sort(addresses)
      members = @workspace.members.where(email: addresses).pluck(:email).to_set(&:downcase)
      invited = @workspace.workspace_invitations.pending.where(email: addresses).pluck(:email).to_set(&:downcase)

      @skipped = []
      @invitable = addresses.select do |email|
        reason = if !email.match?(URI::MailTo::EMAIL_REGEXP) then :invalid
                 elsif members.include?(email) then :member
                 elsif invited.include?(email) then :invited
                 end
        @skipped << Skipped.new(email, reason) if reason
        reason.nil?
      end
    end
  end
end

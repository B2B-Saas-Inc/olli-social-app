# frozen_string_literal: true

module MemberImport
  # The people a directory lists who could join, and those it lists who
  # cannot, counted by reason.
  class Directory
    Person = Data.define(:email, :name, :photo_url)

    # Read no further than this, so that a very large organization cannot fill
    # the cache or the page. The admin is told when the list was cut.
    MAX_PEOPLE = 5_000

    class Error < StandardError; end

    Result = Data.define(:source, :people, :skipped, :truncated) do
      # Drops the workspace's members and pending invitations, which are
      # counted as skipped.
      def for_workspace(workspace)
        emails = people.map(&:email)
        members = workspace.members.where(email: emails).pluck(:email).to_set(&:downcase)
        invited = workspace.workspace_invitations.pending.where(email: emails).pluck(:email).to_set(&:downcase)
        open = people.reject { |person| members.include?(person.email) || invited.include?(person.email) }

        counts = skipped.merge("member" => people.count { |p| members.include?(p.email) },
                               "invited" => people.count { |p| invited.include?(p.email) && members.exclude?(p.email) })
        with(people: open, skipped: counts.select { |_reason, count| count.positive? })
      end

      def as_json(*)
        { source: source, people: people.map(&:to_h), skipped: skipped, truncated: truncated }
      end

      def self.from_h(data)
        data = data.with_indifferent_access
        new(source: data[:source], people: data[:people].map { |person| Person.new(**person.symbolize_keys) },
            skipped: data[:skipped].to_h, truncated: data[:truncated])
      end
    end

    # Counts people under a reason they are left out.
    class Tally
      attr_reader :people, :skipped

      def initialize
        @people = []
        @skipped = Hash.new(0)
        @seen = Set.new
      end

      def skip(reason) = @skipped[reason] += 1

      def add(email:, name:, photo_url:)
        email = email.to_s.strip.downcase
        return skip("no_email") if email.blank?
        return unless @seen.add?(email)

        @people << Person.new(email: email, name: name.presence || email, photo_url: photo_url.presence)
      end

      def full? = @people.size >= MAX_PEOPLE

      def result(source, truncated: false)
        Result.new(source: source, people: @people.sort_by { |p| p.name.downcase }, skipped: @skipped.to_h,
                   truncated: truncated)
      end
    end
  end
end

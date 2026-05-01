class VisitorSession < ApplicationRecord
  include WorkspaceScoped
  include Auditable

  # Validations
  validates :visitor_id, presence: true, uniqueness: { scope: :workspace_id }

  # Scopes
  scope :enriched, -> { where.not(enriched_at: nil) }
  scope :unenriched, -> { where(enriched_at: nil) }
  scope :with_email, -> { where.not(email: nil) }
  scope :recent, -> { order(last_seen_at: :desc) }
  scope :active_this_week, -> { where("last_seen_at >= ?", 1.week.ago) }
  scope :by_company, ->(company) { where("company ILIKE ?", "%#{sanitize_sql_like(company)}%") }
  scope :by_source, ->(source) { where(referrer_source: source) }
  scope :from_social, -> { where(referrer_source: %w[linkedin twitter facebook instagram]) }

  # Methods
  def enriched?
    enriched_at.present?
  end

  def increment_page_views!
    increment!(:page_view_count)
    touch(:last_seen_at)
  end
end

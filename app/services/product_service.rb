# frozen_string_literal: true

class ProductService
  attr_reader :user, :workspace

  def initialize(user, workspace)
    @user = user
    @workspace = workspace
  end

  def add_member(product:, user_id:)
    member = workspace.members
                      .joins(:workspace_memberships)
                      .where(workspace_memberships: { workspace_id: workspace.id, status: :active })
                      .find(user_id)

    membership = product.product_memberships.build(user: member)

    if membership.save
      { success: true, membership: membership }
    else
      { success: false, error: membership.errors.full_messages.join(", ") }
    end
  rescue ActiveRecord::RecordNotFound
    { success: false, error: "User is not an active member of this workspace." }
  end
end

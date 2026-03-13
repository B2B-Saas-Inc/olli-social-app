# frozen_string_literal: true

class CampaignRssFeedPolicy < ApplicationPolicy
  def index?   = member_or_above?
  def show?    = member_or_above?
  def create?  = admin?
  def destroy? = admin?

  class Scope < Scope
    def resolve = scope.all
  end
end

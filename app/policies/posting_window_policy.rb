# frozen_string_literal: true

# Posting windows (spec 8.3, 12.3). Members see the windows and their own open
# slots; admins add, change and delete windows and the rules across them.
class PostingWindowPolicy < ApplicationPolicy
  def index? = member_or_above?
  def show? = member_or_above?
  def create? = admin?
  def update? = admin?
  def destroy? = admin?
  def update_settings? = admin?
  def slots? = member_or_above?

  class Scope < Scope
    def resolve = scope.all
  end
end

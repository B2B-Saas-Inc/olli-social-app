# frozen_string_literal: true

class AmplificationService
  def initialize(user, workspace)
    @user = user
    @workspace = workspace
  end

  # Submit a post for amplification
  # Creates the AmplificationPost record, notifies workspace members, and sends confirmation email
  def submit_for_amplification(params)
    post = @workspace.amplification_posts.build(params)
    post.submitted_by = @user

    unless post.save
      return { success: false, error: "Failed to create amplification post.", details: post.errors.full_messages }
    end

    # Notify all active workspace members except the submitter
    notify_workspace_members(post)

    # Send confirmation email to the submitter
    AmplificationMailer.submission_confirmation(@user, post, @workspace).deliver_later

    { success: true, post: post }
  rescue StandardError => e
    Rails.logger.error("[AmplificationService] submit_for_amplification failed: #{e.message}")
    { success: false, error: "An unexpected error occurred while submitting for amplification." }
  end

  # Current user joins an amplification post
  def join_amplification(post)
    if post.amplification_participants.exists?(user_id: @user.id)
      return { success: false, error: "You have already joined this amplification." }
    end

    participant = post.amplification_participants.create!(user: @user)

    # Notify the post submitter that someone joined
    notify_submitter_of_join(post)

    { success: true, participant: participant }
  rescue ActiveRecord::RecordInvalid => e
    { success: false, error: e.record.errors.full_messages.join(", ") }
  rescue StandardError => e
    Rails.logger.error("[AmplificationService] join_amplification failed: #{e.message}")
    { success: false, error: "An unexpected error occurred while joining amplification." }
  end

  # Current user leaves an amplification post
  def leave_amplification(post)
    participant = post.amplification_participants.find_by(user_id: @user.id)

    unless participant
      return { success: false, error: "You are not a participant in this amplification." }
    end

    participant.destroy!
    { success: true }
  rescue StandardError => e
    Rails.logger.error("[AmplificationService] leave_amplification failed: #{e.message}")
    { success: false, error: "An unexpected error occurred while leaving amplification." }
  end

  private

  def notify_workspace_members(post)
    notification_service = NotificationService.new(workspace: @workspace)

    active_members = @workspace.workspace_memberships
                               .active_members
                               .includes(:user)
                               .where.not(user_id: @user.id)
                               .map(&:user)

    active_members.each do |member|
      notification_service.amplification_request(
        amplification_post: post,
        user: member,
        submitted_by: @user
      )

      # Send amplification request email
      AmplificationMailer.amplification_request(member, post, @workspace).deliver_later
    end
  rescue StandardError => e
    Rails.logger.error("[AmplificationService] notify_workspace_members failed: #{e.message}")
  end

  def notify_submitter_of_join(post)
    return if post.submitted_by_id == @user.id

    notification_service = NotificationService.new(workspace: @workspace)
    notification_service.notify(
      user: post.submitted_by,
      title: "Someone joined your amplification",
      notification_type: "amplification_completed",
      body: "#{@user.display_name || @user.email} joined your amplification for your #{post.platform.capitalize} post.",
      link: "/amplification/#{post.id}",
      metadata: {
        amplification_post_id: post.id,
        participant_user_id: @user.id
      }
    )
  rescue StandardError => e
    Rails.logger.error("[AmplificationService] notify_submitter_of_join failed: #{e.message}")
  end
end

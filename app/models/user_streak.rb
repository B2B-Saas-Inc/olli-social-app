# frozen_string_literal: true

class UserStreak < ApplicationRecord
  belongs_to :user
  belongs_to :workspace

  validates :current_streak, numericality: { greater_than_or_equal_to: 0 }
  validates :longest_streak, numericality: { greater_than_or_equal_to: 0 }

  def active_today?
    last_active_date == Date.current
  end

  def active_yesterday?
    last_active_date == Date.yesterday
  end

  def streak_alive?
    active_today? || active_yesterday?
  end

  def increment!(date = Date.current)
    if last_active_date == date - 1.day || last_active_date.nil?
      new_streak = current_streak + 1
      update!(
        current_streak: new_streak,
        longest_streak: [longest_streak, new_streak].max,
        last_active_date: date,
        streak_start_date: streak_start_date || date
      )
    elsif last_active_date == date
      # Already recorded today, no change
    else
      # Streak broken
      update!(
        current_streak: 1,
        last_active_date: date,
        streak_start_date: date
      )
    end
  end

  def multiplier
    return 1.5 if current_streak >= 5

    1.0
  end
end

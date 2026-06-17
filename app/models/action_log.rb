# frozen_string_literal: true

# Audit trail of every lifecycle action (start/stop/restart) taken through the UI.
class ActionLog < ApplicationRecord
  RESULTS = %w[pending success warning error].freeze

  validates :actor, :action, :target, presence: true
  validates :result, inclusion: { in: RESULTS }

  scope :recent, -> { order(created_at: :desc) }

  # Maps result → a design-system status tone (see components.css data-status).
  def status_tone
    case result
    when "success" then "active"
    when "warning" then "warning"
    when "error"   then "error"
    else "pending"
    end
  end

  # Maps result → an icon name available in components/_icon.
  def icon_name
    case result
    when "success" then "success"
    when "warning" then "warning"
    when "error"   then "error"
    else "clock"
    end
  end
end

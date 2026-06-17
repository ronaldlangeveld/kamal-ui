# frozen_string_literal: true

# Per-request global for the logged-in admin.
class Current < ActiveSupport::CurrentAttributes
  attribute :user
end

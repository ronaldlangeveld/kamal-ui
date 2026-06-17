# frozen_string_literal: true

# Read-model value objects hydrated from Docker. Namespaced to avoid clashing
# with the `kamal` gem's top-level `Kamal` constant.
module Topology
  module_function

  # Compact, humanized duration: "20d", "4d 6h", "3h 12m", "2m", "15s".
  def humanize_duration(seconds)
    seconds = seconds.to_i
    return "0s" if seconds <= 0

    days  = seconds / 86_400
    hours = (seconds % 86_400) / 3600
    mins  = (seconds % 3600) / 60
    secs  = seconds % 60

    if days.positive?
      hours.positive? ? "#{days}d #{hours}h" : "#{days}d"
    elsif hours.positive?
      mins.positive? ? "#{hours}h #{mins}m" : "#{hours}h"
    elsif mins.positive?
      "#{mins}m"
    else
      "#{secs}s"
    end
  end
end

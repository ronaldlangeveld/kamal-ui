# frozen_string_literal: true

class ActivityController < ApplicationController
  def index
    @current_nav = :activity
    @events = ActionLog.recent.limit(200)
  end
end

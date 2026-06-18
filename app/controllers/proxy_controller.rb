# frozen_string_literal: true

class ProxyController < ApplicationController
  # Live request log from kamal-proxy: the last N parsed access entries, newest
  # first. Read-only; the view auto-refreshes via the shared refresh frame.
  TAIL = 200

  def index
    @current_nav = :requests
    @proxy = docker.proxy
    @requests = @proxy ? docker.proxy_request_log(tail: TAIL) : []
  end
end

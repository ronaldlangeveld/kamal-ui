# frozen_string_literal: true

# Minimal, session-based, single-admin authentication.
# Controllers are gated by default; opt out with `allow_unauthenticated_access`.
module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :require_authentication
    helper_method :current_user, :signed_in?
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private

  def current_user
    Current.user
  end

  def signed_in?
    current_user.present?
  end

  def require_authentication
    resume_session || request_authentication
  end

  def resume_session
    Current.user ||= User.find_by(id: session[:user_id])
  end

  def request_authentication
    session[:return_to] = request.fullpath if request.get?
    redirect_to new_session_path, alert: "Please sign in to continue."
  end

  def start_new_session_for(user)
    Current.user = user
    session[:user_id] = user.id
  end

  def terminate_session
    Current.user = nil
    reset_session
  end

  def after_authentication_url
    session.delete(:return_to) || root_url
  end
end

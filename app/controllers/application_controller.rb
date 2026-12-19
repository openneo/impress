require 'async'
require 'async/container'

class ApplicationController < ActionController::Base
  protect_from_forgery

  helper_method :current_user, :support_staff?, :user_signed_in?

  before_action :set_locale

  before_action :configure_permitted_parameters, if: :devise_controller?
  before_action :save_return_to_path,
    if: ->(c) { c.controller_name == 'sessions' && c.action_name == 'new' }

  # Enable profiling tools in development or when logged in as an admin.
  before_action do
    Rack::MiniProfiler.authorize_request if Rails.env.development? || current_user&.admin?
  end

  class AccessDenied < StandardError; end
  rescue_from AccessDenied, with: :on_access_denied

  rescue_from Async::Stop, Async::Container::Terminate,
    with: :on_request_stopped

  rescue_from ActiveRecord::ConnectionTimeoutError, with: :on_db_timeout

  # Malformed input, like a page number or redirect target that's actually a
  # SQL injection probe, is the client's mistake, not ours: answer 400 rather
  # than 500, which also keeps it out of GlitchTip.
  rescue_from WillPaginate::InvalidPage,
    ActionController::Redirecting::UnsafeRedirectError,
    ActionController::BadRequest,
    with: :on_bad_request

  # Pages that only have an HTML template can't answer requests for other
  # formats, like `/swf-assets/1.json` or an `Accept: application/json` client.
  # That's the client asking for something we don't offer: answer 406, like
  # Rails does for a `respond_to` without a matching format. A missing HTML
  # template is still our bug, though, so let that one raise. So is a missing
  # partial, which Rails wraps in an `ActionView::Template::Error`.
  rescue_from ActionView::MissingTemplate, with: :on_missing_template

  def authenticate_user!
    redirect_to(new_auth_user_session_path) unless user_signed_in?
  end

  def authorize_user!
    raise AccessDenied unless user_signed_in? && current_user.id == params[:user_id].to_i
  end

  def current_user
    if auth_user_signed_in?
      User.where(remote_id: current_auth_user.id).first
    else
      nil
    end
  end

  def user_signed_in?
    auth_user_signed_in?
  end

  def infer_locale
    return params[:locale] if valid_locale?(params[:locale])
    return cookies[:locale] if valid_locale?(cookies[:locale])
    Rails.logger.debug "Preferred languages: #{http_accept_language.user_preferred_languages}"
    http_accept_language.language_region_compatible_from(I18n.available_locales.map(&:to_s)) ||
      I18n.default_locale
  end

  def not_found(record_name='record')
    raise ActionController::RoutingError.new("#{record_name} not found")
  end

  def on_access_denied
    render file: 'public/403.html', layout: false, status: :forbidden
  end

  def on_request_stopped
    render file: 'public/stopped.html', layout: false,
      status: :internal_server_error
  end

  def on_bad_request
    render file: 'public/400.html', layout: false, status: :bad_request
  end

  def on_missing_template(error)
    # A bare `raise` re-raises the original exception, wrapper and all.
    raise if request.format.html? || $!.is_a?(ActionView::Template::Error)
    head :not_acceptable
  end

  def on_db_timeout
    render file: 'public/503.html', layout: false,
      status: :service_unavailable
  end

  def redirect_back!(default=:back)
    redirect_to(params[:return_to] || default)
  end
  
  def set_locale
    I18n.locale = infer_locale || I18n.default_locale
  end
  
  def valid_locale?(locale)
    locale && I18n.available_locales.include?(locale.to_sym)
  end

  def configure_permitted_parameters
    # Devise will automatically permit the authentication key (username) and
    # the password, but we need to let the email field through ourselves.
    devise_parameter_sanitizer.permit(:sign_up, keys: [:email])
    devise_parameter_sanitizer.permit(:account_update, keys: [:email])
  end

  def save_return_to_path
    if params[:return_to]
      Rails.logger.debug "Saving return_to path: #{params[:return_to].inspect}"
      session[:devise_return_to] = params[:return_to]
    end
  end

  def after_sign_in_path_for(user)
    return_to = session.delete(:devise_return_to)
    Rails.logger.debug "Using return_to path: #{return_to.inspect}"
    return_to || root_path
  end

  def after_sign_out_path_for(user)
    return_to = params[:return_to]
    Rails.logger.debug "Using return_to path: #{return_to.inspect}"
    return_to || root_path
  end

  def support_staff?
    current_user&.support_staff?
  end

  def support_staff_only
    raise AccessDenied, "Support staff only" unless support_staff?
  end
end


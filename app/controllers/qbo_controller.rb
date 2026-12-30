#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

class QboController < ApplicationController
  include AuthHelper

  # Connecting to QuickBooks and syncing are admin-only. Billing needs the "Bill issues" permission.
  # The webhook is called by Intuit, not a user, and is verified by its signature instead.
  before_action :require_admin, except: [:webhook, :bill]
  before_action :require_login, only: :bill
  skip_before_action :verify_authenticity_token, :check_if_login_required, only: :webhook

  # Session key for the OAuth "state" value, which ties the callback to the admin who started connecting
  OAUTH_STATE_SESSION_KEY = :qbo_oauth_state

  # Initiates the OAuth authentication process by redirecting the user to the QuickBooks authorization URL. The callback URL is generated based on the application's settings and routes.
  def authenticate
    state = SecureRandom.urlsafe_base64(32)
    # Behind a shared return address (QBO_OAUTH_CALLBACK_URL), the state also names this Redmine's host,
    # after a "~", so the router knows which shop to send the callback on to
    state = "#{state}~#{Setting.host_name}" if RedmineQbo.oauth_callback_url
    session[OAUTH_STATE_SESSION_KEY] = state
    redirect_to QboOauthService.authorization_url(callback_url: callback_url, state: state), allow_other_host: true
  end

  # Handles the OAuth callback from QuickBooks. Exchanges the authorization code for access and refresh tokens, saves the connection details, starts a sync, and redirects to the plugin settings page with a success notice. If any error occurs during the process, logs the error and redirects back to the plugin settings page with an error message.
  def oauth_callback
    # Only accept a callback for a connection this admin started (prevents swapping in another QBO company)
    expected_state = session.delete(OAUTH_STATE_SESSION_KEY).to_s
    unless expected_state.present? && ActiveSupport::SecurityUtils.secure_compare(expected_state, params[:state].to_s)
      log "OAuth callback rejected: state did not match"
      return redirect_to plugin_settings_path(:redmine_qbo), flash: { error: I18n.t(:notice_qbo_oauth_state_mismatch) }
    end

    QboOauthService.exchange!(code: params[:code], callback_url: callback_url, realm_id: params[:realmId])

    QboSyncDispatcher.sync!(full_sync: false)
    redirect_to plugin_settings_path(:redmine_qbo), flash: { notice: I18n.t(:label_connected) }

  rescue QboRouterClient::Refused => e
    log "OAuth refused by the QuickBooks router: #{e.message}"
    redirect_to plugin_settings_path(:redmine_qbo), flash: { error: I18n.t(:notice_qbo_company_linked_elsewhere) }
  rescue StandardError => e
    log "OAuth failure: #{e.message}"
    redirect_to plugin_settings_path(:redmine_qbo), flash: { error: I18n.t(:label_error) }
  end

  # Bills what an issue has so far, without closing it: enqueues a job for its unbilled time, and lets other plugins
  # enqueue theirs (the :qbo_bill_issue hook, e.g. redmine_qbo_lineitems' line items). Only time needs an assignee
  # linked to a QuickBooks employee, so without one the rest is still billed, with a warning about the time left.
  def bill
    issue = Issue.visible.find_by(id: params[:id])
    return render_404 unless issue
    return deny_access unless User.current.allowed_to?(:bill_issues, issue.project)

    raise I18n.t(:notice_billing_error_no_customer) unless issue.customer
    employee = issue.assigned_to&.employee_id.present?
    raise I18n.t(:notice_billing_error_no_qbo) if employee && !Qbo.exists?

    others_billed = Qbo.exists? && Redmine::Hook.call_hook(:qbo_bill_issue, { issue: issue }).any?
    raise I18n.t(:notice_billing_error_no_employee) unless employee || others_billed

    BillIssueTimeJob.perform_later(issue.id) if employee

    unmatched = employee ? BillIssueTimeJob.unmatched_activities(issue) : []
    messages = { notice: ERB::Util.h("#{I18n.t(:label_billing_enqueued)} #{issue.customer.name}") }
    if !employee && issue.time_entries.where(billed: [false, nil]).exists?
      messages[:warning] = I18n.t(:notice_billing_time_left_no_employee)
    elsif unmatched.any?
      messages[:warning] = ERB::Util.h(I18n.t(:notice_billing_time_left_no_item, activities: unmatched.join(', ')))
    end
    redirect_to issue, flash: messages

  rescue StandardError => e
    redirect_to issue || root_path, flash: { error: ERB::Util.h(e.message) }
  end

  # Manual sync endpoint to trigger synchronization of QuickBooks entities
  # with the local database. Supports full or partial sync depending on
  # the `full_sync` boolean parameter.
  def sync
    full_sync = ActiveModel::Type::Boolean.new.cast(params[:full_sync])
    QboSyncDispatcher.sync!(full_sync: full_sync)

    redirect_back fallback_location: home_path, flash: { notice: I18n.t(:label_syncing) }
  end

  # Re-reads every record of one synced type, e.g. a companion plugin's vendors: the Sync button of a row in the
  # settings page's Synchronization table that gives no sync_path of its own
  def sync_entity
    model = QboSyncDispatcher.entity(params[:entity])
    return render_404 unless model

    model.sync
    redirect_back fallback_location: plugin_settings_path(:redmine_qbo), flash: { notice: I18n.t(:label_syncing) }
  end

  # Endpoint to receive QuickBooks webhook notifications. Validates the request and processes the payload to sync relevant data to Redmine. Responds with appropriate HTTP status codes based on success or failure of processing.
  def webhook
    QboWebhookProcessor.process!(request: request)
    head :ok

  rescue QboWebhookProcessor::InvalidSignature => e
    log "Webhook refused: #{e.message}"
    head :unauthorized
  rescue StandardError => e
    # Not Intuit's fault: an error status has it send the webhook again
    Rails.logger.error "[QboController] Webhook failure: #{e.class}: #{e.message}"
    head :internal_server_error
  end

  private

  # The OAuth return address Intuit sends the admin back to: QBO_OAUTH_CALLBACK_URL when the server sets one
  # (hosted shops sharing one Intuit app), otherwise this Redmine's own callback, built from its host name setting.
  # The token exchange must send the same address, so both steps use this.
  def callback_url
    RedmineQbo.oauth_callback_url || "#{Setting.protocol}://#{Setting.host_name}#{qbo_oauth_callback_path}"
  end

  # Logs messages with a consistent prefix for easier debugging and monitoring.
  def log(msg)
    Rails.logger.info "[QboController] #{msg}"
  end
end
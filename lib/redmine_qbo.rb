#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

module RedmineQbo
  def self.setup
    # === Models ===
    Issue.prepend RedmineQbo::Patches::IssuePatch
    Journal.prepend RedmineQbo::Patches::JournalPatch
    User.prepend RedmineQbo::Patches::UserPatch

    # === Queries ===
    IssueQuery.prepend RedmineQbo::Patches::QueryPatch
    TimeEntryQuery.prepend RedmineQbo::Patches::TimeEntryQueryPatch

    # === Activity: estimates, invoices and payments, for users who may see them ===
    Redmine::Activity::Fetcher.prepend RedmineQbo::Patches::ActivityFetcherPatch

    # === Search: no Customers for people who can't view them ===
    Redmine::Search.singleton_class.prepend RedmineQbo::Patches::SearchTypesPatch

    # === Controllers ===
    RedmineQbo::Patches::IssuesControllerPatch.apply
    RedmineQbo::Patches::AttachmentsControllerPatch.apply
    SettingsController.prepend RedmineQbo::Patches::SettingsControllerPatch

    # === Helpers / Exports ===
    IssuesHelper.prepend RedmineQbo::Patches::IssuesHelperPatch
    QueriesHelper.prepend RedmineQbo::Patches::QueriesHelperPatch
    Redmine::Export::PDF::IssuesPdfHelper.prepend RedmineQbo::Patches::PdfPatch

    # === Hooks ===
    RedmineQbo::Hooks::IssuesHookListener
    RedmineQbo::Hooks::UsersShowHookListener
    RedmineQbo::Hooks::ViewHookListener

    # === Wiki: {{qbo_doc(...)}} and {{qbo_doc_index}} show the staff guide in doc/ (see Docs) ===
    RedmineQbo::DocMacros.register
    # === Wiki: {{estimate(1068)}} and {{invoice(1234)}} link those documents (see DocumentMacros) ===
    RedmineQbo::DocumentMacros.register

    # === Wiki toolbar: the Insert button, a menu of these macros and other plugins' (see WikiMacros) ===
    [Redmine::WikiFormatting::CommonMark::Helper, Redmine::WikiFormatting::Textile::Helper].each do |helper|
      helper.prepend RedmineQbo::Patches::WikiToolbarPatch
    end

    # === Billing: estimates, invoices, payments, items and accounts ===
    RedmineQboBilling.setup

    # If the SubtaskFieldCopier plugin is installed, register our fields
    if defined?(SubtaskFieldCopier)
      SubtaskFieldCopier.registered_fields << :customer
      SubtaskFieldCopier.registered_fields << :estimate
      
      # Ensure there are no duplicates in case of hot-reloads in development mode
      SubtaskFieldCopier.registered_fields.uniq!
    end
  end

  def self.settings
    Setting.plugin_redmine_qbo
  end

  # Settings a server can set through environment variables instead, e.g. hosted shops that all
  # share one Intuit app. A set variable wins over the plugin setting, and the settings page
  # shows that field as set on the server.
  ENV_SETTINGS = {
    oauth_consumer_key: 'QBO_CLIENT_ID',
    oauth_consumer_secret: 'QBO_CLIENT_SECRET',
    webhook_token: 'QBO_WEBHOOK_TOKEN'
  }.freeze

  # The value of a setting's environment variable, or nil when it isn't set or is blank
  def self.env_setting(key)
    name = ENV_SETTINGS[key.to_sym]
    name && ENV[name].to_s.strip.presence
  end

  def self.setting_from_env?(key)
    env_setting(key).present?
  end

  def self.oauth_consumer_key
    env_setting(:oauth_consumer_key) || settings[:oauth_consumer_key]
  end

  def self.oauth_consumer_secret
    env_setting(:oauth_consumer_secret) || settings[:oauth_consumer_secret]
  end

  # Where Intuit sends the admin back after connecting to QuickBooks. An Intuit app accepts only
  # return addresses registered with it, so hosted shops sharing one app set QBO_OAUTH_CALLBACK_URL
  # to a router that passes each callback on to the right shop's /qbo/oauth_callback.
  # nil = this Redmine's own /qbo/oauth_callback, built from its host name setting.
  def self.oauth_callback_url
    ENV['QBO_OAUTH_CALLBACK_URL'].to_s.strip.presence
  end

  # The router's base address, for confirming the company this Redmine connected (QboRouterClient):
  # QBO_ROUTER_URL (e.g. http://qbo-router:8080 inside docker), else the origin of QBO_OAUTH_CALLBACK_URL.
  def self.router_url
    explicit = ENV['QBO_ROUTER_URL'].to_s.strip.presence
    return explicit.chomp('/') if explicit
    return nil unless (callback = oauth_callback_url)

    uri = URI.parse(callback)
    uri.host && "#{uri.scheme}://#{uri.host}#{":#{uri.port}" unless uri.port == uri.default_port}"
  rescue URI::InvalidURIError
    nil
  end

  # Signs the company confirmation to the router; only the servers have it
  def self.router_secret
    ENV['QBO_ROUTER_SECRET'].to_s.strip.presence
  end

  def self.sandbox_mode?
    settings[:sandbox] ? true : false
  end

  def self.webhook_token_secret
    env_setting(:webhook_token) || settings[:webhook_token]
  end

  # New users get a QuickBooks employee; locking / unlocking a user makes its employee inactive / active
  def self.employee_user_sync?
    settings[:employee_user_sync].to_s == '1'
  end

  # What UserEmployeeJob.check_all set going, for the flash
  def self.employee_check_notice(counts)
    I18n.t(:notice_employee_user_check, **counts)
  end


end
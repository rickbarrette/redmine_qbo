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

  def self.oauth_consumer_key
    settings[:oauth_consumer_key]
  end
  
  def self.oauth_consumer_secret
    settings[:oauth_consumer_secret]
  end

  def self.sandbox_mode?
    settings[:sandbox] ? true : false
  end

  def self.webhook_token_secret
    settings[:webhook_token]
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
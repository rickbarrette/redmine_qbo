#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

Redmine::Plugin.register :redmine_qbo do
  
  # About
  name 'Redmine QBO plugin'
  author 'Rick Barrette'
  description 'A pluging for Redmine to connect with QuickBooks Online: customers, time activities for billable hours when an issue is closed, and estimates, invoices and payments written in Redmine'
  version '2026.12.37'
  url 'https://github.com/rickbarrette/redmine_qbo'
  author_url 'https://barrettefabrication.com'
  settings default: {empty: true}, partial: 'qbo/settings'
  requires_redmine version_or_higher: '6.1.0'
  
  # Add safe attributes for core models
  Issue.safe_attributes :customer_id
  Issue.safe_attributes :estimate_id
  Issue.safe_attributes :invoice_id
  User.safe_attributes :employee_id
  # Billing sets it; only people who may bill can change it (e.g. to bill time again)
  TimeEntry.safe_attributes :billed, if: ->(entry, user) { user.allowed_to?(:bill_issues, entry.project) }
  
  # Global Permissions
  # autocomplete feeds the customer pickers (issue forms, estimates, invoices, payments)
  permission :view_customers, { customers: [:index, :show, :autocomplete] }, global: true
  permission :add_customers, { customers: [:new, :create] }, global: true
  permission :edit_customers, { customers: [:edit, :update] }, global: true
  permission :share_issues_with_customers, { customers: [:share] }, global: true

  # Project permissions
  permission :bill_issues, { qbo: [:bill] }

  # Billing (global): estimates, invoices, payments, issues from estimates
  # customer_info and items feed the customer details and product/service search on the estimate/invoice editor
  # Drafts (QboDraft): each user sees the drafts of the documents they may write
  # Estimate templates (QboEstimateTemplate): saved, edited, used and deleted by anyone who writes estimates
  permission :write_estimates, { qbo_estimates: [:new, :create, :edit, :update, :update_status, :update_follow_up, :source_notes, :part_status, :add_journal, :parts_sheet, :on_order, :customer_info, :items],
                                 qbo_drafts: [:index, :destroy],
                                 qbo_estimate_templates: [:index, :show, :create, :edit, :update, :destroy] }, global: true
  # Sourcing notes and Ordered / Received on estimates, the parts sheet and Parts on order, without writing estimates: the editor
  # opens read-only (see RedmineQboBilling.source_notes_editor?)
  permission :update_source_notes, { qbo_estimates: [:edit, :source_notes, :part_status, :add_journal, :parts_sheet, :on_order] }, global: true
  # Unlocking an estimate linked to an issue (on top of Write estimates); see RedmineQboBilling.linked_estimate_editor?
  permission :edit_linked_estimates, {}, global: true
  permission :send_estimates, { qbo_estimates: [:send_email] }, global: true
  permission :create_estimate_issues, { qbo_estimates: [:issues_preview, :create_issues] }, global: true
  permission :write_invoices, { qbo_invoices: [:new, :create, :edit, :update, :import_options],
                                qbo_estimates: [:customer_info, :items], qbo_drafts: [:index, :destroy] }, global: true
  permission :send_invoices, { qbo_invoices: [:send_email] }, global: true
  # Unlocking an invoice with a payment applied (on top of Write invoices); see RedmineQboBilling.paid_invoice_editor?
  permission :edit_partially_paid_invoices, {}, global: true
  permission :edit_paid_invoices, {}, global: true
  # Voiding an invoice in QuickBooks (on top of Write invoices); see RedmineQboBilling.invoice_voider?
  permission :void_invoices, { qbo_invoices: [:void] }, global: true
  permission :view_payments, { qbo_payments: [:index, :show, :pdf] }, global: true
  permission :receive_payments, { qbo_payments: [:index, :new, :create, :show, :edit, :update, :pdf, :open_invoices],
                                  qbo_estimates: [:customer_info] }, global: true
  # Refunds for canceled orders, returned parts and paid invoices (SOP-OPS-014): restocking fee, refund check
  # or card refund
  permission :issue_refunds, { qbo_refunds: [:new, :create, :new_invoice, :create_invoice, :show, :pdf, :email] }, global: true
  permission :view_business_reports, { qbo_reports: [:index] }, global: true
  # The product/service list, accounts and their syncs are admin-only (see ItemsController, AccountsController)
  
  # Estimates, invoices and payments on the activity page (QboActivity): the overall page only, for users with
  # View customers or Write estimates / invoices, and View or Receive payments. Estimates' sourcing history
  # (QboEstimateJournal) for those who may update sourcing notes.
  # (plugin: picks their icons from this plugin's sprite, assets/images/icons.svg)
  activity_provider :qbo_estimates, class_name: 'Estimate', plugin: :redmine_qbo
  activity_provider :qbo_estimate_sourcing, class_name: 'QboEstimateJournal', plugin: :redmine_qbo
  activity_provider :qbo_invoices, class_name: 'Invoice', plugin: :redmine_qbo
  activity_provider :qbo_payments, class_name: 'Payment', plugin: :redmine_qbo

  # Register top menu items
  menu :top_menu, :customers, { controller: :customers, action: :index }, caption: :label_customers, if: Proc.new {User.current.allowed_to?(:view_customers, nil, global: true)}
  menu :top_menu, :qbo_reports, { controller: :qbo_reports, action: :index }, caption: :label_business_report,
       after: :customers, if: Proc.new { User.current.allowed_to?(:view_business_reports, nil, global: true) }
    
  Redmine::Search.map do |search|
    search.register :customers
  end

end

RedmineQbo.setup

#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Billing in Redmine: writing, editing and emailing QuickBooks estimates and invoices, receiving payments,
# the QuickBooks product/service list and accounts, and creating issues from estimates. Called from
# RedmineQbo.setup. (It began as the separate redmine_qbo_billing plugin, hence the name; other plugins use
# its hooks and RedmineQboBilling::EstimateWriter.create_estimate.)
module RedmineQboBilling
  # Any one of these opens every estimate or invoice (see estimate_viewer? and invoice_viewer?)
  ESTIMATE_VIEW_PERMISSIONS = %i[view_customers write_estimates update_source_notes].freeze
  INVOICE_VIEW_PERMISSIONS = %i[view_customers write_invoices view_payments receive_payments issue_refunds].freeze

  def self.setup
    # Invoice lines that bill time activities need a LinkedTxn
    RedmineQboBilling::Patches::InvoiceLineItemLinkedTxn.apply!

    # Hooks
    RedmineQboBilling::Hooks::QboHookListener
    RedmineQboBilling::Hooks::PrintDocumentsHookListener

    # Administration menu: the QuickBooks product/service list (accounts are reached from it)
    Redmine::MenuManager.map :admin_menu do |menu|
      menu.push :redmine_qbo_items, { controller: 'items', action: 'index' }, icon: 'list', caption: :label_items,
                html: { class: 'icon icon-list' } unless menu.exists?(:redmine_qbo_items)
    end
  end

  # Suggestions for the editor's custom field boxes for a customer, from plugins answering
  #   :qbo_billing_field_options, { customer: } => { field_id => [{ value:, label: }, ...] }
  # (e.g. redmine_qbo_vehicles: the customer's vehicles for its VIN field). Returns { "2" => [...] }.
  # The shop's name for documents such as the refund PDF, from other plugins (e.g. redmine_qbo_reminders'
  # shop name) through :qbo_mail_settings, each returning { shop_name: }; blank falls back to Redmine's title.
  # Customer emails go out from QuickBooks (estimates, invoices, refunds), so other keys are ignored.
  def self.mail_settings
    Redmine::Hook.call_hook(:qbo_mail_settings, {}).select { |result| result.is_a?(Hash) }
                 .reduce({}) { |merged, result| merged.merge(result.symbolize_keys.compact_blank) }
  rescue StandardError => e
    Rails.logger.warn "[RedmineQboBilling] Could not read mail settings from plugins: #{e.message}"
    {}
  end

  def self.field_options(customer)
    return {} unless customer

    Redmine::Hook.call_hook(:qbo_billing_field_options, { customer: customer }).each_with_object({}) do |result, merged|
      next unless result.is_a?(Hash)

      result.each do |field, options|
        id = (field.respond_to?(:id) ? field.id : field).to_s
        list = Array(options).filter_map do |option|
          option = option.to_h.symbolize_keys
          value = option[:value].to_s.strip
          { value: value, label: option[:label].to_s.presence || value } unless value.empty?
        end
        (merged[id] ||= []).concat(list).uniq! { |o| o[:value].upcase }
      end
    end
  rescue StandardError => e
    Rails.logger.warn "[RedmineQboBilling] Custom field suggestions failed: #{e.message}"
    {}
  end

  # Custom field values for a document's work orders, from plugins answering
  #   :qbo_billing_field_defaults, { customer:, issues: } => { field_id => value }
  # (e.g. redmine_qbo_vehicles: the work orders' VIN). Used for an invoice made from an estimate, for the
  # fields the estimate leaves blank, and for an estimate started from an issue. Others start blank. Returns { "2" => "..." }.
  def self.field_defaults(customer, issues: [])
    return {} unless customer

    Redmine::Hook.call_hook(:qbo_billing_field_defaults, { customer: customer, issues: Array(issues) })
                 .each_with_object({}) do |result, merged|
      next unless result.is_a?(Hash)
      EstimateForm.custom_field_hash(result).each { |id, value| merged[id] ||= value if value.present? }
    end
  rescue StandardError => e
    Rails.logger.warn "[RedmineQboBilling] Custom field defaults failed: #{e.message}"
    {}
  end

  # True when the issue gets a Create Estimate link: it has a customer, and the user may write estimates
  def self.issue_estimate_link?(issue, user = User.current)
    writer?(user) && issue&.customer.present?
  end

  # True when the user may write estimates
  def self.writer?(user = User.current)
    user.allowed_to?(:write_estimates, nil, global: true)
  end

  # True when the user may update estimates' sourcing notes and their parts' Ordered / Received (and print the
  # parts sheet): Write estimates, or "Update estimate sourcing notes" alone, which opens the editor read-only
  def self.source_notes_editor?(user = User.current)
    writer?(user) || user.allowed_to?(:update_source_notes, nil, global: true)
  end

  # True when estimate links open the estimate editor rather than the PDF: for those who may write estimates or
  # update their sourcing notes
  def self.estimate_editor_link?(user = User.current)
    source_notes_editor?(user)
  end

  # True when the user may email estimates to customers
  def self.sender?(user = User.current)
    user.allowed_to?(:send_estimates, nil, global: true)
  end

  # True when the user may receive customer payments
  def self.payment_receiver?(user = User.current)
    user.allowed_to?(:receive_payments, nil, global: true)
  end

  # True when the user may refund customers' credit (SOP-OPS-014)
  def self.refunder?(user = User.current)
    user.allowed_to?(:issue_refunds, nil, global: true)
  end

  # True when the user may see customer payments (receiving them includes seeing them)
  def self.payment_viewer?(user = User.current)
    user.allowed_to?(:view_payments, nil, global: true) || payment_receiver?(user)
  end

  # True when the user may unlock and change an estimate linked to an issue (e.g. a customer asks for changes to
  # an estimate already on the diagnostic work order): "Edit estimates linked to issues" on top of "Write estimates"
  def self.linked_estimate_editor?(user = User.current)
    writer?(user) && user.allowed_to?(:edit_linked_estimates, nil, global: true)
  end

  # True when the user may open any estimate's PDF: View customers, or Write estimates or Update estimate sourcing
  # notes (the editor shows them the whole estimate). Others open only the estimates attached to issues they can
  # see (see estimate_pdf_allowed?).
  def self.estimate_viewer?(user = User.current)
    ESTIMATE_VIEW_PERMISSIONS.any? { |permission| user.allowed_to?(permission, nil, global: true) }
  end

  # True when a logged-in user may open this estimate's PDF: estimate_viewer?, or it's attached to an issue they
  # can see (the issue page links to it). Share-link customers are checked by the controllers instead.
  def self.estimate_pdf_allowed?(estimate, user = User.current)
    estimate_viewer?(user) || Issue.visible(user).where(estimate_id: estimate.id).exists?
  end

  # The same for invoices: invoice_viewer?, or every one of them is attached to an issue the user can see
  def self.invoice_pdfs_allowed?(invoice_ids, user = User.current)
    return true if invoice_viewer?(user)

    ids = Array(invoice_ids).map(&:to_s).uniq
    visible = Invoice.joins(:issues).merge(Issue.visible(user)).where(id: ids).distinct.pluck(:id).map(&:to_s)
    ids.any? && (ids - visible).empty?
  end

  # True when the user may open any invoice's PDF: View customers, Write invoices, View or Receive payments, or
  # Issue refunds (those pages link to invoices). Others open only the invoices attached to issues they can see.
  def self.invoice_viewer?(user = User.current)
    INVOICE_VIEW_PERMISSIONS.any? { |permission| user.allowed_to?(permission, nil, global: true) }
  end

  # True when the user may write invoices
  def self.invoice_writer?(user = User.current)
    user.allowed_to?(:write_invoices, nil, global: true)
  end

  # True when the user may unlock and change an invoice with a payment applied: a paid-off one needs
  # "Edit paid invoices", a partly paid one "Edit partially paid invoices" (both on top of "Write invoices")
  def self.paid_invoice_editor?(fully_paid, user = User.current)
    invoice_writer?(user) &&
      user.allowed_to?(fully_paid ? :edit_paid_invoices : :edit_partially_paid_invoices, nil, global: true)
  end

  # True when the user may void invoices: "Void invoices" on top of "Write invoices" (the Void button is on the
  # invoice editor)
  def self.invoice_voider?(user = User.current)
    invoice_writer?(user) && user.allowed_to?(:void_invoices, nil, global: true)
  end

  # True when the user may email invoices to customers
  def self.invoice_sender?(user = User.current)
    user.allowed_to?(:send_invoices, nil, global: true)
  end
end

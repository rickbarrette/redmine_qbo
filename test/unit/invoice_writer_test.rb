#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

require File.expand_path('../test_helper', __dir__)

class InvoiceWriterTest < ActiveSupport::TestCase
  include QboFakeServiceHelper
  fixtures :projects, :users, :issues, :trackers, :issue_statuses, :enumerations

  Writer = RedmineQboBilling::InvoiceWriter
  Form = RedmineQboBilling::EstimateForm

  def setup
    @customer = local_customer
    @fake = install_fake_quickbooks
    stub_company
    stub_local_syncs
    Issue.where(estimate_id: [598, 599]).update_all(estimate_id: nil)
    Invoice.where(id: [601, 602]).delete_all
    @user = User.find(2)
    @user.stubs(:today).returns(Date.new(2026, 11, 20))
  end

  def estimate(**options)
    qbo_estimate(customer_name: 'Jane Customer', doc_number: '1068', status: 'Accepted',
                 custom_fields: [qbo_custom_field(1, 'Sales Rep', 'Ricky'), qbo_custom_field(2, 'VIN', '')],
                 lines: [qbo_sales_line(2, 10, 'Labor', 2, 120, taxable: false, description: 'Install #1: lift'),
                         qbo_sales_line(4, 11, 'Brake pads', 4, 30)], **options)
  end

  # Invoice #1234: $360 of lines plus $8.40 tax
  def invoice(total: '368.40', balance: '368.40', **options)
    doc = qbo_invoice(customer_name: 'Jane Customer', doc_number: '1234', total: total, balance: balance,
                      lines: [qbo_sales_line(1, 10, 'Labor', 2, 120, taxable: false), qbo_sales_line(2, 11, 'Brake pads', 4, 30)],
                      **options)
    doc.txn_tax_detail = Quickbooks::Model::TransactionTaxDetail.new
    doc.txn_tax_detail.total_tax = BigDecimal('8.40')
    doc
  end

  def form(attrs = {})
    Form.new({ document: 'invoice', customer_id: '9101', txn_date: '2026-11-20',
               lines: [Form::Line.new(item_id: '10', quantity: '2', rate: '120')] }.merge(attrs))
  end

  def allow(*permissions)
    @user.stubs(:allowed_to?).returns(false)
    permissions.each { |p| @user.stubs(:allowed_to?).with(p, nil, global: true).returns(true) }
  end

  # ---- new invoices ----

  def test_new_form
    result = Writer.new_form(customer: @customer, user: @user)
    assert result.invoice?
    assert_equal '2026-11-20', result.txn_date
    assert_equal 'Payment due on receipt', result.customer_memo
    assert_equal @user.name, result.sales_person
  end

  def test_from_estimate
    @fake.add(estimate(lines: [qbo_sales_line(2, 10, 'Labor', 2, 120), qbo_discount_line(24, percent: 10)]))
    Issue.find(1).update_column(:estimate_id, 598)
    RedmineQboBilling.expects(:field_defaults).with(@customer, issues: [Issue.find(1)]).returns('2' => 'VINFROMISSUE')
    result = Writer.from_estimate(598, user: @user)
    assert_equal '1068', result.converted_from
    assert_equal ['598'], result.linked_estimate_ids
    assert_equal 'Ricky', result.sales_person
    assert_equal({ '2' => 'VINFROMISSUE', '1' => 'Ricky' }, result.custom_fields)
    assert_equal '10', result.discount_value
    assert_equal [nil], result.lines.map(&:id)
    # Linked to the estimate line it came from (the discount isn't a line)
    assert_equal [%w[598 2 1068]], result.lines.map { |l| [l.estimate_id, l.estimate_line_id, l.estimate_number] }
  end

  def test_from_estimate_links_sales_and_note_lines
    @fake.add(estimate(lines: [qbo_note_line(1, 'Notes'), qbo_sales_line(2, 10, 'Labor', 2, 120),
                               qbo_note_line(3, 'Subtotal: $240.00'), qbo_sales_line(4, 11, 'Brake pads', 4, 30)]))
    lines = Writer.from_estimate(598, user: @user).lines
    # Every line but the subtotal
    assert_equal [true, true, false, true], lines.map(&:from_estimate?)
    assert_equal ['1', '2', nil, '4'], lines.map(&:estimate_line_id)
  end

  def test_create_keeps_which_estimate_lines_it_took
    @fake.add(estimate)
    QboInvoiceLineSource.delete_all
    from_estimate = Form::Line.new(item_id: '10', quantity: '2', rate: '120', estimate_id: '598', estimate_line_id: '2',
                                   estimate_number: '1068')
    saved = Writer.save(form(linked_estimate_ids: ['598'],
                             lines: [Form::Line.new(description: 'Notes'), Form::Line.new(kind: 'subtotal'), from_estimate,
                                     Form::Line.new(item_id: '11', quantity: '1', rate: '5')]),
                        user: @user)
    created = @fake.created.first
    # Nothing on the QuickBooks lines, the estimate on the invoice
    assert(created.line_items.all? { |l| Array(l.linked_transactions).empty? })
    assert_equal [%w[Estimate 598]], created.linked_transactions.map { |t| [t.txn_type, t.txn_id] }

    # QuickBooks gives the lines ids (the subtotal after the note is a line too, so the estimate's is line 3)
    saved.line_items.each_with_index { |line, i| line.id = (i + 1).to_s }
    Writer.record_line_sources(form(lines: [Form::Line.new(description: 'Notes'), Form::Line.new(kind: 'subtotal'), from_estimate,
                                            Form::Line.new(item_id: '11', quantity: '1', rate: '5')]), saved)
    assert_equal [%w[5000 3 598 2 1068]],
                 QboInvoiceLineSource.pluck(:invoice_id, :line_id, :estimate_id, :estimate_line_id, :estimate_number)

    # Read back with the invoice
    saved.total = BigDecimal('245')
    lines = Writer.form_from_remote(saved).lines
    assert_equal [nil, nil, '598', nil], lines.map(&:estimate_id)
    assert_equal '1068', lines.third.estimate_number

    # Saving again replaces them
    QboInvoiceLineSource.record('5000', {})
    assert_equal 0, QboInvoiceLineSource.count
  end

  def test_keeps_the_estimated_hours_time_replaced
    QboInvoiceLineSource.delete_all
    time = Form::Line.from_params(item_id: '10', quantity: '3.5', rate: '120', time_activity_id: '71', estimated_quantity: '3.00')
    # Only time lines have estimated hours, and only numbers count
    plain = Form::Line.from_params(item_id: '10', quantity: '1', rate: '120', estimated_quantity: '3')
    odd = Form::Line.from_params(item_id: '10', quantity: '1', rate: '120', time_activity_id: '72', estimated_quantity: 'x')
    QboInvoiceLineSource.record('5000', { '1' => time, '2' => plain, '3' => odd })
    assert_equal [['1', nil, 3]], QboInvoiceLineSource.pluck(:line_id, :estimate_id, :estimated_quantity)

    read = QboInvoiceLineSource.apply('5000', [Form::Line.new(id: '1', time_activity_id: '71'), Form::Line.new(id: '2')])
    assert_equal ['3', nil], read.map(&:estimated_quantity)
    assert_not read.first.from_estimate?

    # With the estimate the replaced line came from
    time.assign_attributes(estimate_id: '598', estimate_line_id: '2', estimate_number: '1068')
    QboInvoiceLineSource.record('5000', { '1' => time })
    read = QboInvoiceLineSource.apply('5000', [Form::Line.new(id: '1', time_activity_id: '71')]).first
    assert_equal %w[598 2 1068 3], [read.estimate_id, read.estimate_line_id, read.estimate_number, read.estimated_quantity]
  end

  def test_from_estimate_refuses_billed_estimates
    assert_raises(Writer::Error) { Writer.from_estimate(999, user: @user) }
    Invoice.create!(id: 601, doc_number: '1234', customer_id: 9101, txn_date: Date.new(2026, 11, 12))
    @fake.add(estimate(links: [qbo_link('Invoice', 601)]))
    error = assert_raises(Writer::Error) { Writer.from_estimate(598, user: @user) }
    assert_equal I18n.t(:error_estimate_already_invoiced, number: '1068', invoice: '1234'), error.message
  end

  def test_billing_error
    assert_nil Writer.billing_error(estimate)
    assert_equal I18n.t(:error_estimate_closed_billed, number: '1068', status: 'Closed'),
                 Writer.billing_error(estimate(status: 'Closed'))
    assert_equal I18n.t(:error_estimate_rejected, number: '1068'), Writer.billing_error(estimate(status: 'Rejected'))
    assert_equal I18n.t(:error_estimate_already_invoiced, number: '1068', invoice: '777'),
                 Writer.billing_error(estimate(links: [qbo_link('Invoice', 777)]))
  end

  # ---- reading ----

  def test_form_from_remote
    result = Writer.form_from_remote(invoice(balance: '100', links: [qbo_link('Estimate', 598), qbo_link('Payment', 9)]))
    assert result.invoice?
    assert_equal '1234', result.doc_number
    assert_equal ['598'], result.linked_estimate_ids
    assert_equal BigDecimal('268.40'), result.amount_paid
    assert_equal :paid, result.locked
    assert_nil Writer.form_from_remote(invoice).locked
  end

  def test_paid_helpers
    assert_not Writer.paid?(invoice)
    assert_not Writer.paid?(qbo_invoice)
    assert Writer.paid?(invoice(balance: '100'))
    assert_not Writer.fully_paid?(invoice(balance: '100'))
    assert Writer.fully_paid?(invoice(balance: '0'))
    assert_equal BigDecimal('0'), Writer.amount_paid(invoice)
  end

  def test_estimated_total_scales_the_tax
    remote = invoice
    assert_equal BigDecimal('368.40'), Writer.estimated_total(form(lines: [Form::Line.new(item_id: '1', rate: '360')]), remote)
    assert_equal BigDecimal('184.20'), Writer.estimated_total(form(lines: [Form::Line.new(item_id: '1', rate: '180')]), remote)
    remote.txn_tax_detail.total_tax = 0
    assert_equal BigDecimal('180'), Writer.estimated_total(form(lines: [Form::Line.new(item_id: '1', rate: '180')]), remote)
  end

  # Invoice #1127 on the sandbox: $665.09 of lines ($315.09 taxable at 9.5%, $29.93 tax), $690 paid, and Zero
  # the balance's $4.81 discount. Scaling the rounded tax gave $689.99 and refused the save; QuickBooks charges
  # $29.72 and the total is exactly $690.
  def test_estimated_total_at_the_exact_tax_percent
    detail = Quickbooks::Model::TaxLineDetail.new
    detail.tax_percent = BigDecimal('9.5')
    detail.net_amount_taxable = BigDecimal('315.09')
    line = Quickbooks::Model::TaxLine.new
    line.tax_line_detail = detail
    remote = invoice
    remote.total = BigDecimal('695.02')
    remote.txn_tax_detail.total_tax = BigDecimal('29.93')
    remote.txn_tax_detail.lines = [line]
    lines = [Form::Line.new(item_id: '1', rate: '7.10', taxable: '1'), Form::Line.new(item_id: '2', rate: '307.99', taxable: '1'),
             Form::Line.new(item_id: '3', quantity: '14', rate: '25', taxable: '0')]
    edited = form(lines: lines)
    edited.discount_type = 'amount'
    edited.discount_value = '4.81'
    assert_equal BigDecimal('690.00'), Writer.estimated_total(edited, remote)
  end

  # ---- saving ----

  def test_create_closes_its_estimates_and_credits_their_sales_person
    @fake.add(estimate)
    Writer.save(form(linked_estimate_ids: ['598']), user: @user)
    created = @fake.created.first
    assert_equal({ 1 => 'Ricky' }, created.custom_fields.to_h { |f| [f.id, f.string_value] })
    assert_equal [%w[Estimate 598]], created.linked_transactions.map { |t| [t.txn_type, t.txn_id] }
    closed = @fake.updated.first
    assert_equal ['598', 'Closed'], [closed.id, closed.txn_status]
  end

  def test_create_refuses_an_estimate_billed_meanwhile
    @fake.add(estimate(status: 'Converted'))
    assert_raises(Writer::Error) { Writer.save(form(linked_estimate_ids: ['598']), user: @user) }
    assert_empty @fake.created
    assert_raises(Writer::Error) { Writer.save(form(linked_estimate_ids: ['999']), user: @user) }
  end

  def test_create_with_time_and_due_date
    Writer.save(form(due_date: '2026-12-20', lines: [Form::Line.new(item_id: '10', quantity: '1.5', rate: '120',
                                                                    time_activity_id: '77', description: 'Install #1: lift')]),
                user: @user)
    created = @fake.created.first
    assert_equal Date.new(2026, 12, 20), created.due_date
    assert_equal [%w[TimeActivity 77]], created.linked_transactions.map { |t| [t.txn_type, t.txn_id] }
    assert_equal '77', created.line_items.first.linked_transactions.first.txn_id
    assert_equal @user.name, created.custom_fields.first.string_value
  end

  def test_update_keeps_payment_links
    remote = @fake.add(invoice(links: [qbo_link('Estimate', 598), qbo_link('Payment', 9), qbo_link('TimeActivity', 5)]))
    @fake.add(estimate(status: 'Closed'))
    edited = Writer.form_from_remote(remote)
    Writer.save(edited, user: @user)
    update = @fake.updated.first
    assert_equal [%w[Estimate 598], %w[Payment 9]], update.linked_transactions.map { |t| [t.txn_type, t.txn_id] }
    # Already closed: left alone
    assert_equal 1, @fake.updated.size
  end

  def test_paid_invoice_needs_unlocking_and_permission
    remote = @fake.add(invoice(balance: '0'))
    edited = Writer.form_from_remote(remote)
    error = assert_raises(Writer::Error) { Writer.save(edited, user: @user) }
    assert_equal I18n.t(:error_invoice_paid), error.message

    allow(:write_invoices, :edit_partially_paid_invoices)
    error = assert_raises(Writer::Error) { Writer.save(edited, user: @user, unlock: true) }
    assert_equal I18n.t(:error_invoice_paid_not_allowed), error.message

    allow(:write_invoices, :edit_paid_invoices)
    Writer.save(edited, user: @user, unlock: true)
    assert_equal 1, @fake.updated.size
  end

  def test_unlocked_invoice_cannot_drop_below_what_was_paid
    allow(:write_invoices, :edit_paid_invoices)
    remote = @fake.add(invoice(balance: '0'))
    edited = Writer.form_from_remote(remote)
    edited.discount_type = 'amount'
    edited.discount_value = '50'
    error = assert_raises(Writer::Error) { Writer.save(edited, user: @user, unlock: true) }
    assert_match '$368.40', error.message
  end

  def test_update_refuses_stale_and_bundled_invoices
    remote = @fake.add(invoice)
    stale = Writer.form_from_remote(remote)
    stale.sync_token = '1'
    assert_raises(Writer::Conflict) { Writer.save(stale, user: @user) }
    bundle = Quickbooks::Model::InvoiceLineItem.new
    bundle.group_line_detail!
    remote.line_items = [bundle]
    assert_raises(Writer::Error) { Writer.save(Writer.form_from_remote(remote).tap { |f| f.lines = form.lines }, user: @user) }
    assert_raises(Writer::Error) { Writer.save(form(id: '999'), user: @user) }
    assert_raises(Writer::Error) { Writer.save(form(customer_id: '424242'), user: @user) }
  end

  # ---- voiding ----

  def test_void
    @fake.add(invoice)
    voided = Writer.void(601)
    assert_equal ['601'], @fake.voided
    assert Writer.voided?(voided)
    assert_equal :voided, Writer.form_from_remote(voided).locked
    error = assert_raises(Writer::Error) { Writer.void(601) }
    assert_equal I18n.t(:error_invoice_already_voided, number: '1234'), error.message
    # A voided invoice isn't saved over
    form = Writer.form_from_remote(voided)
    assert_raises(Writer::Error) { Writer.save(form, user: @user) }
  end

  def test_void_refuses_paid_and_missing_invoices
    @fake.add(invoice(balance: '100'))
    error = assert_raises(Writer::Error) { Writer.void(601) }
    assert_equal I18n.t(:error_invoice_void_paid, number: '1234'), error.message
    assert_empty @fake.voided
    assert_raises(Writer::Error) { Writer.void(999) }
  end

  def test_voided_needs_the_note_and_a_zero_total
    refute Writer.voided?(invoice)
    refute Writer.voided?(invoice(total: '0', balance: '0'))
    note = invoice
    note.private_note = 'Voided'
    refute Writer.voided?(note)
    note.total = BigDecimal('0')
    assert Writer.voided?(note)
  end

  def test_close_estimates_survives_errors
    @fake.add(estimate)
    @fake.define_singleton_method(:update) { |_doc, sparse: false| raise StandardError, 'down' }
    assert_nothing_raised { Writer.close_estimates(%w[598 598 999]) }
  end

  def test_send_email
    @fake.add(invoice)
    Writer.send_email(601, 'jane@example.com')
    assert_equal [%w[601 jane@example.com]], @fake.sent
    assert_raises(Writer::Error) { Writer.send_email(999, 'x@example.com') }
  end

  def test_estimate_sales_person
    @fake.add(estimate(id: 598, custom_fields: []))
    @fake.add(estimate(id: 599))
    assert_equal 'Ricky', Writer.estimate_sales_person(%w[598 599])
    assert_nil Writer.estimate_sales_person([])
    stub_company(custom_fields: [{ id: 2, name: 'VIN' }])
    assert_nil Writer.estimate_sales_person(%w[599])
  end

  def test_invoice_number
    assert_equal '601', Writer.invoice_number(601)
    Invoice.create!(id: 601, doc_number: '1234', customer_id: 9101, txn_date: Date.new(2026, 11, 12))
    assert_equal '1234', Writer.invoice_number('601')
  end

  # ---- importing ----

  def time_activity(id, hours: nil, minutes: nil, status: 'Billable', customer_id: 9101, start: nil, finish: nil)
    activity = Quickbooks::Model::TimeActivity.new
    activity.id = id.to_s
    activity.txn_date = '2026-11-18'
    activity.customer_ref = qbo_ref(customer_id)
    activity.employee_ref = qbo_ref(3, 'Tech One')
    activity.item_ref = qbo_ref(10, 'Labor')
    activity.hourly_rate = '120'
    activity.hours = hours
    activity.minutes = minutes
    activity.start_time = start
    activity.end_time = finish
    activity.billable_status = status
    activity.description = 'Install #1: lift kit'
    activity
  end

  def test_activity_hours
    assert_equal BigDecimal('1.5'), Writer.activity_hours(time_activity(1, hours: 1, minutes: 30))
    timed = time_activity(2, start: DateTime.new(2026, 11, 18, 8), finish: DateTime.new(2026, 11, 18, 10, 30))
    timed.break_minutes = 30
    assert_equal BigDecimal('2'), Writer.activity_hours(timed)
    assert_equal BigDecimal('0'), Writer.activity_hours(time_activity(3))
  end

  def test_import_options
    @fake.query_results = {
      'FROM TimeActivity' => [time_activity(71, hours: 2), time_activity(72, hours: 1, status: 'HasBeenBilled'),
                              time_activity(73, hours: 1, customer_id: 9999)],
      'FROM Estimate' => [estimate(id: 598, status: 'Pending'), estimate(id: 599, status: 'Closed')]
    }
    Issue.find(2).update_column(:estimate_id, 598)
    result = Writer.import_options(@customer, issue_ids: [3])
    assert_equal ['71'], result[:time_activities].map { |t| t[:id] }
    time = result[:time_activities].first
    assert_equal ['1', '2', '120', '240.0', 'Tech One', false], time.values_at(:issue_id, :quantity, :rate, :amount, :employee, :taxable)
    assert_equal ['598'], result[:estimates].map { |e| e[:id] }
    open = result[:estimates].first
    assert_equal '1', open[:issue_id]
    assert_match '#2:', open[:issue]
    assert_equal 2, open[:lines].size
    assert_equal %w[598 2 1068], open[:lines].first.values_at(:estimate_id, :estimate_line_id, :estimate_number)
    assert_kind_of Hash, result[:issue_values]
  end

  def test_import_flags_old_time_and_estimates
    @fake.query_results = { 'FROM TimeActivity' => [time_activity(71, hours: 2)], 'FROM Estimate' => [estimate] }
    # Time on 11/18 and the estimate on 11/10: 30 days back from 12/15 is 11/15
    result = Writer.import_options(@customer, today: Date.new(2026, 12, 15))
    assert_equal 30, result[:import_days]
    assert_equal [false], result[:time_activities].map { |t| t[:old] }
    assert_equal [true], result[:estimates].map { |e| e[:old] }

    with_settings plugin_redmine_qbo: Setting.plugin_redmine_qbo.merge('import_days' => '0') do
      result = Writer.import_options(@customer, today: Date.new(2027, 6, 1))
      assert_equal [false, false], (result[:time_activities] + result[:estimates]).map { |e| e[:old] }
    end
  end

  def test_time_falls_back_to_recent_time
    @fake.fail_query = /CustomerRef/
    @fake.query_results = { 'TxnDate >=' => [time_activity(71, hours: 2)] }
    assert_equal ['71'], Writer.open_time_activities(@customer).map { |t| t[:id] }
  end
end

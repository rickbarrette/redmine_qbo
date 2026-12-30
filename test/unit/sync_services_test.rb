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

# SyncServiceBase and the entity sync services: QuickBooks records cached locally
class SyncServicesTest < ActiveSupport::TestCase
  include QboFakeServiceHelper
  fixtures :projects, :users, :issues, :trackers, :issue_statuses, :enumerations

  def setup
    Customer.where(id: [9101, 9102]).delete_all
    Estimate.remove_deleted_in_qbo([598, 599])
    Invoice.remove_deleted_in_qbo([601, 602])
    Payment.where(id: [801, 802, 803]).delete_all
    Employee.where(id: 31).delete_all
    Account.where(id: 84).delete_all
    QboSyncStatus.delete_all
    @fake = install_fake_quickbooks
  end

  def remote_customer(id, name, active: true, phone: nil)
    customer = Quickbooks::Model::Customer.new(id: id.to_s, display_name: name, active: active)
    if phone
      customer.primary_phone = Quickbooks::Model::TelephoneNumber.new
      customer.primary_phone.free_form_number = phone
    end
    customer
  end

  def test_customer_sync_by_id
    @fake.add(remote_customer(9101, 'jane customer', phone: '(401) 555-0101'))
    CustomerSyncService.new.sync_by_id(9101)
    customer = Customer.find(9101)
    assert_equal ['Jane Customer', '4015550101'], [customer.name, customer.phone_number]
  end

  def test_inactive_customer_is_removed
    local_customer(9101)
    @fake.add(remote_customer(9101, 'Jane Customer', active: false))
    CustomerSyncService.new.sync_by_id(9101)
    assert_not Customer.exists?(9101)
  end

  def test_full_sync_in_pages_reports_progress
    QboSyncStatus.running('Customer')
    @fake.query_results = { 'Customer' => [remote_customer(9101, 'Jane'), remote_customer(9102, 'Bob')] }
    CustomerSyncService.new.sync(full_sync: true)
    assert_equal %w[Bob Jane], Customer.where(id: [9101, 9102]).order(:name).pluck(:name)
    assert_equal 'SELECT * FROM Customer ORDER BY Id', @fake.queries.last
    assert_equal 2, QboSyncStatus.find_by(entity: 'Customer').processed
  end

  def test_incremental_sync_asks_for_changes_since_the_last_update
    local_customer(9101)
    CustomerSyncService.new.sync
    assert_match(/WHERE MetaData.LastUpdatedTime > '\d{4}-\d\d-\d\dT/, @fake.queries.last)
  end

  def test_estimate_sync
    local_customer(9101)
    remote = qbo_estimate(doc_number: '1068', status: 'Pending', total: '368.40',
                          lines: [qbo_sales_line(1, 10, 'Labor', 2, 120)])
    remote.txn_tax_detail = Quickbooks::Model::TransactionTaxDetail.new(total_tax: BigDecimal('8.40'))
    @fake.add(remote)
    Setting.stubs(:plugin_redmine_qbo).returns({})
    EstimateSyncService.new.sync_by_id(598)
    estimate = Estimate.find(598)
    assert_equal ['1068', 'Pending', BigDecimal('368.40'), 2.0, BigDecimal('8.40'), 9101],
                 [estimate.doc_number, estimate.txn_status, estimate.total_amount, estimate.hours, estimate.tax_amount, estimate.customer_id]
  end

  # QuickBooks' settings are read once per sync, not per estimate (which got the sync throttled)
  def test_estimate_sync_keeps_the_sales_person
    @fake.query_results = { 'Estimate' => [
      qbo_estimate(id: 598, doc_number: '598', custom_fields: [qbo_custom_field(1, 'Sales Rep', 'John Smith')]),
      qbo_estimate(id: 599, doc_number: '599')
    ] }
    Setting.stubs(:plugin_redmine_qbo).returns({})
    company = RedmineQboBilling::Company
    company.expects(:settings).twice.returns(custom_fields: [{ id: 1, name: 'Sales Rep' }])
    EstimateSyncService.new.sync(full_sync: true)
    assert_equal ['John Smith', nil], [598, 599].map { |id| Estimate.find(id).sales_person }

    # Unavailable: asked once, and the names stay
    company.unstub(:settings)
    company.expects(:settings).once.returns({})
    EstimateSyncService.new.sync(full_sync: true)
    assert_equal 'John Smith', Estimate.find(598).sales_person
  end

  def test_estimate_sync_by_doc_number
    local_customer(9101)
    @fake.add(qbo_estimate(doc_number: '1068'))
    EstimateSyncService.new.sync_by_doc_number('1068')
    assert Estimate.exists?(598)
  end

  def test_invoice_sync_attaches_issues
    local_customer(9101)
    Issue.find(1).update_columns(customer_id: 9101)
    remote = qbo_invoice(doc_number: '1234', total: 100, balance: 100,
                         lines: [qbo_sales_line(1, 10, 'Labor', 1, 100, description: 'Install #1: lift')])
    @fake.add(remote)
    InvoiceSyncService.new.sync_by_id(601)
    invoice = Invoice.find(601)
    assert_equal ['1234', BigDecimal('100'), nil], [invoice.doc_number, invoice.balance, invoice.paid_on]
    assert_includes Issue.find(1).invoices, invoice
  end

  def test_unchanged_record_is_not_saved_again
    # Already synced with the contact details (none in QuickBooks)
    local_customer(9101, 'Jane Customer').update_columns(email: '', billing_address: '', shipping_address: '', notes: '')
    @fake.add(remote_customer(9101, 'Jane Customer'))
    Customer.any_instance.expects(:save!).never
    CustomerSyncService.new.sync_by_id(9101)
  end

  def test_payment_waits_for_its_customer
    @fake.add(Quickbooks::Model::Payment.new(id: '801', total: BigDecimal('50'), unapplied_amount: BigDecimal('0'),
                                             txn_date: Date.new(2026, 11, 2), customer_ref: qbo_ref(424_242)))
    PaymentSyncService.new.sync_by_id(801)
    payment = Payment.find(801)
    assert_nil payment.customer_id
    assert_equal BigDecimal('50'), payment.total_amount
  end

  def test_customer_sync_keeps_the_balance
    local_customer(9101, 'Jane Customer')
    remote = remote_customer(9101, 'Jane Customer')
    remote.balance = BigDecimal('125.50')
    @fake.add(remote)
    CustomerSyncService.new.sync_by_id(9101)
    assert_equal BigDecimal('125.50'), Customer.find(9101).balance
  end

  def test_customer_sync_keeps_contact_details_without_asking_quickbooks
    local_customer(9101, 'Jane Customer')
    remote = remote_customer(9101, 'Jane Customer')
    remote.email_address = 'jane@example.com'
    address = Quickbooks::Model::PhysicalAddress.new
    address.line1 = '123 Main St'
    address.city = 'Springfield'
    address.country_sub_division_code = 'RI'
    address.postal_code = '02900'
    remote.billing_address = address
    remote.notes = 'Gate code 1234'
    @fake.add(remote)
    Customer.any_instance.expects(:details).never
    CustomerSyncService.new.sync_by_id(9101)
    customer = Customer.find(9101)
    assert_equal 'jane@example.com', customer.email
    assert_equal "123 Main St\nSpringfield, RI 02900", customer.billing_address_text
    assert_equal '', customer.shipping_address_text
    assert_equal 'Gate code 1234', customer.notes
  end

  def test_customer_sync_keeps_the_taxable_flag
    local_customer(9101, 'Jane Customer')
    remote = remote_customer(9101, 'Jane Customer')
    remote.taxable = 'false'
    @fake.add(remote)
    CustomerSyncService.new.sync_by_id(9101)
    assert_equal false, Customer.find(9101).taxable
    remote.taxable = 'true'
    CustomerSyncService.new.sync_by_id(9101)
    assert_equal true, Customer.find(9101).taxable
    remote.taxable = nil
    CustomerSyncService.new.sync_by_id(9101)
    assert_nil Customer.find(9101).taxable
  end

  # A payment received in QuickBooks: its webhook names only the payment, so the customer is read again
  def test_payment_sync_refreshes_its_customers_balance
    local_customer(9101, 'Jane Customer').update_columns(balance: 200, updated_at: 1.hour.ago)
    remote = remote_customer(9101, 'Jane Customer')
    remote.balance = BigDecimal('0')
    @fake.add(remote)
    @fake.add(Quickbooks::Model::Payment.new(id: '801', total: BigDecimal('200'), unapplied_amount: BigDecimal('0'),
                                             txn_date: Date.new(2026, 11, 2), customer_ref: qbo_ref(9101)))
    PaymentSyncService.new.sync_by_id(801)
    customer = Customer.find(9101)
    assert_equal BigDecimal('0'), customer.balance
    # Saved, so the cached QuickBooks details start over too
    assert customer.updated_at > 1.minute.ago
  end

  def test_invoice_sync_refreshes_its_customers_balance
    local_customer(9101, 'Jane Customer')
    remote = remote_customer(9101, 'Jane Customer')
    remote.balance = BigDecimal('100')
    @fake.add(remote)
    @fake.add(qbo_invoice(doc_number: '1234', total: 100, balance: 100,
                          lines: [qbo_sales_line(1, 10, 'Labor', 1, 100)]))
    InvoiceSyncService.new.sync_by_id(601)
    assert_equal BigDecimal('100'), Customer.find(9101).balance
  end

  def test_employee_and_account_sync
    @fake.add(Quickbooks::Model::Employee.new(id: '31', display_name: 'Tech One', active: true))
    EmployeeSyncService.new.sync_by_id(31)
    assert_equal 'Tech One', Employee.find(31).name
    # An inactive employee stays, so the users linked to it keep it
    @fake.add(Quickbooks::Model::Employee.new(id: '31', display_name: 'Tech One', active: false))
    EmployeeSyncService.new.sync_by_id(31)
    assert_equal false, Employee.find(31).active
    @fake.add(Quickbooks::Model::Account.new(id: '84', name: 'Sales', classification: 'Revenue', active: true))
    AccountSyncService.new.sync_by_id(84)
    assert_equal ['Sales', 'Revenue', true], Account.find(84).values_at(:name, :classification, :active)
  end

  def test_a_bad_record_is_logged_not_raised
    @fake.add(remote_customer(9101, ''))
    assert_nothing_raised { CustomerSyncService.new.sync_by_id(9101) }
    assert_not Customer.exists?(9101)
  end

  def test_a_record_inserted_meanwhile_is_updated
    local_customer(9101, 'Old Name')
    @fake.add(remote_customer(9101, 'New Name'))
    service = CustomerSyncService.new
    calls = 0
    Customer.stubs(:find_or_initialize_by).with { calls += 1 }.returns(Customer.new(id: 9101), Customer.find(9101))
    Customer.any_instance.stubs(:save!).raises(ActiveRecord::RecordNotUnique).then.returns(true)
    service.sync_by_id(9101)
    assert_equal 2, calls
  end

  def remote_payment(id, total = '50')
    Quickbooks::Model::Payment.new(id: id.to_s, total: BigDecimal(total), unapplied_amount: BigDecimal('0'),
                                   txn_date: Date.new(2026, 11, 2))
  end

  def local_payment(id, updated_at: 1.day.ago)
    payment = Payment.new(id: id, total_amount: 75, txn_date: Date.new(2026, 11, 3))
    payment.skip_qbo_push = true
    payment.save!
    payment.update_columns(updated_at: updated_at)
  end

  def test_full_sync_removes_payments_deleted_in_quickbooks
    local_payment(801)
    local_payment(802)
    @fake.query_results = { 'Payment' => [remote_payment(801)] }
    PaymentSyncService.new.sync(full_sync: true)
    assert Payment.exists?(801)
    assert_not Payment.exists?(802)
  end

  def test_full_sync_keeps_payments_saved_while_it_ran
    local_payment(802, updated_at: 1.minute.from_now)
    local_payment(803, updated_at: nil)
    @fake.query_results = { 'Payment' => [remote_payment(801)] }
    PaymentSyncService.new.sync(full_sync: true)
    assert Payment.exists?(802)
    assert_not Payment.exists?(803)
  end

  def test_full_sync_that_sees_no_payments_removes_none
    local_payment(802)
    @fake.query_results = { 'Payment' => [] }
    PaymentSyncService.new.sync(full_sync: true)
    assert Payment.exists?(802)
  end

  def test_incremental_sync_removes_no_payments
    local_payment(802)
    @fake.query_results = { 'Payment' => [remote_payment(801)] }
    PaymentSyncService.new.sync
    assert Payment.exists?(802)
  end

  def test_full_sync_of_other_records_removes_none
    local_customer(9102)
    Customer.where(id: 9102).update_all(updated_at: 1.day.ago)
    @fake.query_results = { 'Customer' => [remote_customer(9101, 'Jane')] }
    CustomerSyncService.new.sync(full_sync: true)
    assert Customer.exists?(9102)
  end

  def local_invoice(id, updated_at: 1.day.ago)
    invoice = Invoice.new(id: id, doc_number: id.to_s, txn_date: Date.new(2026, 11, 3), total_amount: 100)
    invoice.skip_qbo_push = true
    invoice.save!
    invoice.update_columns(updated_at: updated_at)
    invoice
  end

  def local_estimate(id, updated_at: 1.day.ago)
    estimate = Estimate.new(id: id, doc_number: id.to_s, txn_date: Date.new(2026, 11, 3), total_amount: 100)
    estimate.skip_qbo_push = true
    estimate.save!
    estimate.update_columns(updated_at: updated_at)
    estimate
  end

  def test_full_sync_removes_invoices_deleted_in_quickbooks_with_their_links
    local_invoice(601)
    gone = local_invoice(602)
    gone.issues << Issue.find(1)
    QboInvoiceLineSource.create!(invoice_id: '602', line_id: '1', estimate_id: '598', estimate_number: '1068')
    QboInvoiceLineSource.create!(invoice_id: '601', line_id: '1', estimate_id: '598', estimate_number: '1068')
    @fake.query_results = { 'Invoice' => [qbo_invoice(id: 601, doc_number: '601', txn_date: Date.new(2026, 11, 3))] }
    Setting.stubs(:plugin_redmine_qbo).returns({})
    InvoiceSyncService.new.sync(full_sync: true)
    assert Invoice.exists?(601)
    assert_not Invoice.exists?(602)
    assert_not Issue.find(1).invoice_ids.include?(602)
    assert_equal ['601'], QboInvoiceLineSource.where(invoice_id: %w[601 602]).pluck(:invoice_id)
  ensure
    QboInvoiceLineSource.where(invoice_id: %w[601 602]).delete_all
  end

  def test_full_sync_removes_estimates_deleted_in_quickbooks_with_their_links
    local_estimate(598)
    local_estimate(599)
    Issue.where(id: 1).update_all(estimate_id: 599)
    QboEstimateLineIssue.create!(estimate_id: 599, line_id: '1', issue_id: 1)
    @fake.query_results = { 'Estimate' => [qbo_estimate(id: 598, doc_number: '598')] }
    Setting.stubs(:plugin_redmine_qbo).returns({})
    EstimateSyncService.new.sync(full_sync: true)
    assert Estimate.exists?(598)
    assert_not Estimate.exists?(599)
    assert_nil Issue.find(1).estimate_id
    assert_not QboEstimateLineIssue.exists?(estimate_id: 599)
  ensure
    QboEstimateLineIssue.where(estimate_id: 599).delete_all
  end

  def test_removing_a_deleted_estimate_leaves_other_issues_alone
    local_estimate(598)
    local_estimate(599)
    Issue.where(id: 1).update_all(estimate_id: 598)
    Estimate.remove_deleted_in_qbo('599')
    assert_equal 598, Issue.find(1).estimate_id
    assert Estimate.exists?(598)
  end

  def test_full_sync_keeps_records_quickbooks_still_has
    local_payment(801)
    local_payment(802)
    # Missed by the pages, but found when asked for by id
    @fake.query_results = { 'Id IN' => [remote_payment(802)], 'Payment' => [remote_payment(801)] }
    PaymentSyncService.new.sync(full_sync: true)
    assert Payment.exists?(802)
    assert_includes @fake.queries.last, "Id IN ('802')"
  end

  def test_incremental_sync_starts_from_the_last_complete_sync
    QboSyncMark.delete_all
    @fake.query_results = { 'Customer' => [remote_customer(9101, 'Jane')] }
    travel_to(Time.utc(2026, 11, 20, 12)) { CustomerSyncService.new.sync }
    # A webhook updating one customer doesn't move it
    Customer.where(id: 9101).update_all(updated_at: Time.utc(2026, 11, 25))
    CustomerSyncService.new.sync
    assert_includes @fake.queries.last, "LastUpdatedTime > '2026-11-20T11:55:00Z'"
  end

  def test_a_failed_record_is_read_again_by_the_next_sync
    QboSyncMark.delete_all
    before = Time.utc(2026, 11, 1)
    QboSyncMark.create!(entity: 'Customer', synced_to: before)
    @fake.query_results = { 'Customer' => [remote_customer(9101, '')] }
    CustomerSyncService.new.sync
    assert_not Customer.exists?(9101)
    assert_equal before, QboSyncMark.synced_to('Customer')
  end
end

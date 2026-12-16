#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.


require File.expand_path('../test_helper', __dir__)

# The {{estimate(1068)}} and {{invoice(1234)}} wiki macros (RedmineQbo::DocumentMacros)
class DocumentMacrosTest < Redmine::HelperTest
  include ERB::Util
  fixtures :projects, :users, :email_addresses, :members, :member_roles, :roles, :issues, :trackers,
           :issue_statuses, :enumerations, :enabled_modules

  CUSTOMER_ID = 9312
  ESTIMATE_ID = 9412
  INVOICE_IDS = [9512, 9513].freeze

  def setup
    super
    User.current = User.find(1)
    Estimate.where(id: ESTIMATE_ID).delete_all
    Customer.where(id: CUSTOMER_ID).delete_all
    customer = Customer.new(id: CUSTOMER_ID, name: 'Jane Customer', phone_number: '555-0100')
    customer.skip_qbo_push = true
    customer.save!
    Estimate.create!(id: ESTIMATE_ID, doc_number: '1068', customer_id: CUSTOMER_ID)
    Invoice.where(id: INVOICE_IDS).delete_all
    Invoice.create!(id: INVOICE_IDS[0], doc_number: '1234', txn_date: Date.new(2026, 12, 1), customer_id: CUSTOMER_ID)
    Invoice.create!(id: INVOICE_IDS[1], doc_number: '1235', txn_date: Date.new(2026, 12, 2), customer_id: CUSTOMER_ID)
    RedmineQboBilling.stubs(:estimate_editor_link?).returns(false)
    RedmineQboBilling.stubs(:invoice_writer?).returns(false)
  end

  def test_links_the_estimate_pdf_by_number
    html = textilizable('For Estimate {{estimate(1068)}}')
    assert_includes html, %(href="/estimates/#{ESTIMATE_ID}")
    assert_includes html, '>1068</a>'
  end

  # Those who may write estimates or update their sourcing notes
  def test_estimate_editors_go_to_the_editor
    RedmineQboBilling.stubs(:estimate_editor_link?).returns(true)
    assert_includes textilizable('{{estimate(1068)}}'), %(href="/qbo_estimates/#{ESTIMATE_ID}/edit")
  end

  def test_without_a_number_it_links_the_issues_estimate
    issue = Issue.find(1)
    issue.update_columns(estimate_id: ESTIMATE_ID)
    issue.description = 'Estimate {{estimate}}'
    assert_includes textilizable(issue, :description), %(href="/estimates/#{ESTIMATE_ID}")

    journal = Journal.new(journalized: issue, notes: 'See {{estimate}}')
    assert_includes textilizable(journal, :notes), %(href="/estimates/#{ESTIMATE_ID}")
  end

  def test_an_unknown_estimate_shows_its_number
    html = textilizable('Estimate {{estimate(9999)}}')
    assert_includes html, 'Estimate 9999'
    assert_not_includes html, '<a'
  end

  def test_links_the_invoice_pdf_by_number
    html = textilizable('Billed on Invoice {{invoice(1234)}}')
    assert_includes html, %(href="/invoices/#{INVOICE_IDS[0]}")
    assert_includes html, '>1234</a>'
  end

  def test_invoice_writers_go_to_the_invoice_editor
    RedmineQboBilling.stubs(:invoice_writer?).returns(true)
    assert_includes textilizable('{{invoice(1234)}}'), %(href="/qbo_invoices/#{INVOICE_IDS[0]}/edit")
  end

  def test_without_a_number_it_links_all_the_issues_invoices
    issue = Issue.find(1)
    issue.invoices = Invoice.where(id: INVOICE_IDS).to_a
    issue.description = 'Invoices {{invoice}}'
    html = textilizable(issue, :description)
    assert_includes html, %(href="/invoices/#{INVOICE_IDS[0]}")
    assert_includes html, %(href="/invoices/#{INVOICE_IDS[1]}")
  ensure
    issue&.invoices&.clear
  end

  def test_an_unknown_invoice_shows_its_number
    html = textilizable('Invoice {{invoice(9999)}}')
    assert_includes html, 'Invoice 9999'
    assert_not_includes html, '<a'
  end

  def test_without_pdf_access_the_number_is_not_linked
    no_billing_permissions
    User.current = User.find(2) # jsmith, a member of project 1
    Issue.where(estimate_id: ESTIMATE_ID).update_all(estimate_id: nil)
    html = textilizable('{{estimate(1068)}} {{invoice(1234)}}')
    assert_includes html, '1068 1234'
    assert_not_includes html, '<a'
  end

  def test_documents_on_an_issue_the_user_can_see_link_the_pdf
    no_billing_permissions
    User.current = User.find(2)
    issue = Issue.find(1)
    issue.update_columns(estimate_id: ESTIMATE_ID)
    issue.invoices = [Invoice.find(INVOICE_IDS[0])]
    html = textilizable('{{estimate(1068)}} {{invoice(1234)}} {{invoice(1235)}}')
    assert_includes html, %(href="/estimates/#{ESTIMATE_ID}")
    assert_includes html, %(href="/invoices/#{INVOICE_IDS[0]}")
    assert_not_includes html, %(href="/invoices/#{INVOICE_IDS[1]}")
  ensure
    issue&.invoices&.clear
  end

  def test_share_link_customers_get_pdf_links_only_for_their_issue
    User.current = User.anonymous
    issue = Issue.find(1)
    issue.update_columns(estimate_id: ESTIMATE_ID)
    issue.invoices = [Invoice.find(INVOICE_IDS[0])]
    assert_not_includes textilizable('{{estimate(1068)}}'), '<a'

    CustomerToken.where(issue_id: 1).delete_all
    session[:token] = CustomerToken.create!(issue_id: 1, expires_at: 1.week.from_now).token
    html = textilizable('{{estimate(1068)}} {{invoice(1234)}} {{invoice(1235)}}')
    assert_includes html, %(href="/estimates/#{ESTIMATE_ID}")
    assert_includes html, %(href="/invoices/#{INVOICE_IDS[0]}")
    assert_not_includes html, %(href="/invoices/#{INVOICE_IDS[1]}")
  ensure
    issue&.invoices&.clear
  end

  private

  def no_billing_permissions
    Role.all.each do |role|
      role.remove_permission!(:view_customers, :write_estimates, :write_invoices, :view_payments,
                              :receive_payments, :issue_refunds)
    end
  end
end

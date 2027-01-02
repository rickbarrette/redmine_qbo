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

# What the redmine_print_agents plugin may send to an office printer: the hook's answer, and the same people as the
# PDFs' own pages. It doesn't need that plugin.
class PrintDocumentsTest < Redmine::IntegrationTest
  include QboEditorTestHelper

  PERMISSIONS = %i[view_customers write_estimates update_source_notes write_invoices view_payments receive_payments issue_refunds].freeze

  def setup
    super
    Role.find(1).remove_permission!(*PERMISSIONS)
    Estimate.where(id: [598, 599]).delete_all
    Estimate.create!(id: 598, doc_number: '1068', customer_id: 9101)
    Estimate.create!(id: 599, doc_number: '1069', customer_id: 9101)
    Issue.find(1).update_column(:estimate_id, 598)
    @fake.pdf_body = '%PDF-1.4 made up'
  end

  def documents
    Redmine::Hook.call_hook(:print_agents_documents).flatten.index_by { |document| document[:type] }
  end

  def user(*permissions)
    Role.find(1).remove_permission!(*PERMISSIONS)
    permissions.each { |permission| Role.find(1).add_permission!(permission) }
    User.find(2)
  end

  def title(type, id, *permissions)
    documents[type][:title].call(id.to_s, user(*permissions))
  end

  def view
    Struct.new(:nothing) { def edit_qbo_estimate_url(id) = "http://test.host/qbo_estimates/#{id}/edit" }.new
  end

  def test_paths_are_pages_of_ours
    %w[estimate invoice payment refund parts_sheet].each do |type|
      assert Rails.application.routes.recognize_path(documents[type][:path].sub(':id', '12'))[:controller], type
    end
  end

  def test_estimates
    assert_equal 'Estimate 1069', title('estimate', 599, :view_customers)
    assert_nil title('estimate', 599), 'not on a work order they can see'
    assert_equal 'Estimate 1068', title('estimate', 598)
    assert_nil title('estimate', 424_242)
    @fake.add(qbo_estimate(id: 598, doc_number: '1068'))
    assert_equal '%PDF-1.4 made up', documents['estimate'][:pdf].call('598', view)
  end

  def test_invoices
    Invoice.where(id: 601).delete_all
    Invoice.create!(id: 601, doc_number: '1234', customer_id: 9101, txn_date: Date.new(2026, 11, 12))
    assert_nil title('invoice', 601)
    assert_equal 'Invoice 1234', title('invoice', 601, :view_payments)
    @fake.add(qbo_invoice(id: 601, doc_number: '1234'))
    assert_equal '%PDF-1.4 made up', documents['invoice'][:pdf].call('601', view)
    @fake.define_singleton_method(:pdf) { |_doc| raise Quickbooks::ServiceUnavailable }
    assert_equal({ error: I18n.t(:error_qbo_busy) }, documents['invoice'][:pdf].call('601', view))
  end

  def test_payments_and_refunds
    assert_nil title('payment', 77, :view_customers)
    assert_equal 'Payment receipt 77', title('payment', 77, :view_payments)
    assert_nil title('refund', 424_242, :issue_refunds), 'there is none'
    assert_nil title('refund', 1, :view_payments)
  end

  def test_parts_sheets
    @fake.add(qbo_estimate(id: 598, doc_number: '1068'))
    assert_nil title('parts_sheet', 598, :view_customers)
    assert_equal 'Parts sheet 1068', title('parts_sheet', 598, :update_source_notes)
    assert documents['parts_sheet'][:pdf].call('598', view).start_with?('%PDF')
  end
end

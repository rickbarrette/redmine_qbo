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

# The Parts on order page: estimates with parts ordered but not received
class PartsOnOrderTest < Redmine::IntegrationTest
  include QboEditorTestHelper

  def setup
    Estimate.delete_all
    QboEstimateLineNote.delete_all
  end

  def teardown
    Estimate.delete_all
    QboEstimateLineNote.delete_all
  end

  def estimate(id, status: 'Accepted')
    record = Estimate.new(id: id, doc_number: "E#{id}", txn_date: Date.current, total_amount: 100, txn_status: status, customer: @customer)
    record.skip_qbo_push = true
    record.save!
  end

  def part(estimate_id, line, ordered: nil, received: nil, **attributes)
    QboEstimateLineNote.create!(estimate_id: estimate_id, line_id: line.to_s, position: line, label: "Part #{estimate_id}-#{line}",
                                ordered_at: ordered, ordered_by: (User.find(2) if ordered), received_at: received, **attributes)
  end

  def test_lists_only_parts_on_order_longest_wait_first
    (1..4).each { |id| estimate(id) }
    estimate(5, status: 'Closed')
    part(1, 2, ordered: 2.days.ago)
    part(1, 1, ordered: 1.day.ago, note: 'Vendor <A>')
    part(1, 3, ordered: 9.days.ago, received: 1.day.ago)
    part(2, 1, ordered: 9.days.ago, received: 1.day.ago)
    part(3, 1, note: 'Not ordered')
    part(5, 1, ordered: 5.days.ago)
    part(99, 1, ordered: 5.days.ago) # its estimate isn't synced

    listed = QboEstimateLineNote.on_order_by_estimate.map { |e, parts| [e.id, parts.map(&:line_id)] }
    assert_equal [[5, %w[1]], [1, %w[1 2]]], listed

    login_with(:update_source_notes, :view_customers)
    get '/qbo_estimates/on_order'
    assert_response :success
    assert_select 'table.qbo-on-order tbody', 2
    assert_select 'table.qbo-on-order tbody tr', 3
    assert_select 'table.qbo-on-order a[href=?]', '/qbo_estimates/1/edit', 1
    assert_select 'td.qbo-on-order-note', text: 'Vendor <A>'
    assert_select 'td.qbo-on-order-date[title*=?]', User.find(2).name, 3

    get '/customers'
    assert_select 'a[href=?]', '/qbo_estimates/on_order', text: /\(2\)/
  end

  def test_nothing_on_order
    login_with(:write_estimates)
    get '/qbo_estimates/on_order'
    assert_response :success
    assert_select 'p.nodata'
  end

  def test_needs_write_estimates_or_sourcing_notes
    login_with(:view_customers)
    get '/qbo_estimates/on_order'
    assert_response :forbidden
    get '/customers'
    assert_select 'a[href=?]', '/qbo_estimates/on_order', 0
  end
end

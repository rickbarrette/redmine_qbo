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

# Sourcing notes on estimate lines, kept in Redmine only (QboEstimateLineNote)
class QboEstimateLineNoteTest < ActiveSupport::TestCase
  include QboFakeServiceHelper
  fixtures :projects, :users, :issues, :trackers, :issue_statuses, :enumerations

  Line = RedmineQboBilling::EstimateForm::Line

  def setup
    QboEstimateLineNote.delete_all
    QboEstimateLineIssue.delete_all
  end

  def labor(id, text)
    qbo_sales_line(id, 10, 'Labor', 2, 190, description: text)
  end

  def estimate
    qbo_estimate(lines: [labor(1, 'Install lift'), qbo_sales_line(2, 21, 'Parts:Lift Kit', 1, 900, description: 'RC 2.5in kit'),
                         qbo_subtotal_line(3), labor(4, 'Alignment')])
  end

  def test_replace_keeps_jobs_labels_and_drops_blanks
    QboEstimateLineNote.create!(estimate_id: 598, line_id: '4', note: 'old')
    QboEstimateLineNote.replace(estimate, { '2' => ' Vendor A, #12345 ', '1' => '', '9' => 'not a line' }, user: User.find(2))

    notes = QboEstimateLineNote.where(estimate_id: 598).to_a
    assert_equal ['2'], notes.map(&:line_id)
    note = notes.first
    assert_equal ['Vendor A, #12345', '1', 'Lift Kit — RC 2.5in kit', 1, 2],
                 [note.note, note.job_line_id, note.label, note.position, note.updated_by_id]
    assert_equal({ '2' => 'Vendor A, #12345' }, QboEstimateLineNote.for_estimate(598))
  end

  # New lines get their QuickBooks ids from the saved estimate, by position
  def test_store_matches_new_lines_by_position
    form = RedmineQboBilling::EstimateForm.new(lines: [
      Line.new(item_id: '10', item_name: 'Labor', description: 'Install lift', rate: '190'),
      Line.new(item_id: '21', item_name: 'Lift Kit', description: 'RC 2.5in kit', rate: '900', source_note: 'Vendor B'),
      Line.new(kind: Line::SUBTOTAL),
      Line.new(item_id: '10', item_name: 'Labor', description: 'Alignment', rate: '190', source_note: 'Sublet to Shop C'),
      Line.new
    ])
    # As sent: the editor's subtotal is a description line; QuickBooks adds its own subtotal and the discount
    saved = qbo_estimate(lines: [labor(1, 'Install lift'), qbo_sales_line(2, 21, 'Lift Kit', 1, 900, description: 'RC 2.5in kit'),
                                 qbo_note_line(3, 'Subtotal: $1,280.00'), labor(4, 'Alignment'), qbo_subtotal_line(5),
                                 qbo_discount_line(50)])
    QboEstimateLineNote.store(form, saved)
    assert_equal({ '2' => 'Vendor B', '4' => 'Sublet to Shop C' }, QboEstimateLineNote.for_estimate(598))
  end

  # ---- Ordered / Received ----

  def test_set_status_creates_the_line_record_from_the_estimate
    user = User.find(2)
    fetched = 0
    record = QboEstimateLineNote.set_status(598, '2', 'ordered', true, user: user) { fetched += 1; estimate }
    assert_equal 1, fetched
    assert record.persisted?
    assert_nil record.note
    assert_equal ['ordered', '1', 'Lift Kit — RC 2.5in kit', 1, user], [record.status, record.job_line_id, record.label, record.position, record.ordered_by]
    assert_match(/\AOrdered by #{user.name}, /, record.status_title('ordered', ->(t) { t.to_s }))
    assert_nil record.status_title('received', ->(t) { t.to_s })

    # The record exists now: QuickBooks isn't read again
    record = QboEstimateLineNote.set_status(598, '2', 'received', true, user: User.find(3)) { fetched += 1; estimate }
    assert_equal 1, fetched
    assert_equal ['received', user, User.find(3)], [record.status, record.ordered_by, record.received_by]
  end

  def test_received_implies_ordered_and_clearing_ordered_clears_both
    record = QboEstimateLineNote.set_status(598, '2', 'received', true) { estimate }
    assert record.ordered? && record.received?

    record = QboEstimateLineNote.set_status(598, '2', 'received', false)
    assert_equal 'ordered', record.status

    QboEstimateLineNote.set_status(598, '2', 'received', true)
    QboEstimateLineNote.set_status(598, '2', 'ordered', false)
    # No note and nothing ticked: nothing to keep
    assert_not QboEstimateLineNote.exists?(estimate_id: 598, line_id: '2')
  end

  def test_clearing_status_keeps_the_note
    QboEstimateLineNote.replace(estimate, { '2' => 'Vendor A' })
    QboEstimateLineNote.set_status(598, '2', 'ordered', true)
    QboEstimateLineNote.set_status(598, '2', 'ordered', false)
    assert_equal({ '2' => 'Vendor A' }, QboEstimateLineNote.for_estimate(598))
  end

  def test_set_status_on_a_line_not_on_the_estimate
    assert_nil QboEstimateLineNote.set_status(598, '99', 'ordered', true) { estimate }
    assert_nil QboEstimateLineNote.set_status(598, '2', 'ordered', false) { flunk 'not read to clear' }
    assert_raises(ArgumentError) { QboEstimateLineNote.set_status(598, '2', 'shipped', true) }
    assert_equal 0, QboEstimateLineNote.count
  end

  # Saving the estimate with the note cleared keeps the ordered part; a line taken off the estimate loses it
  def test_replace_keeps_ordered_lines_without_a_note
    QboEstimateLineNote.set_status(598, '2', 'ordered', true) { estimate }
    QboEstimateLineNote.replace(estimate, { '2' => '' })
    record = QboEstimateLineNote.find_by(estimate_id: 598, line_id: '2')
    assert record.ordered?
    assert_empty QboEstimateLineNote.for_estimate(598)

    QboEstimateLineNote.replace(qbo_estimate(lines: [labor(1, 'Install lift')]), {})
    assert_equal 0, QboEstimateLineNote.count
  end

  def test_for_issue
    QboEstimateLineNote.replace(estimate, { '2' => 'Vendor B', '4' => 'Sublet' })
    job_issue = Issue.find(2)
    QboEstimateLineIssue.create!(estimate_id: 598, line_id: '1', issue: job_issue)
    assert_equal ['Vendor B'], QboEstimateLineNote.for_issue(job_issue).map(&:note)

    parent = Issue.find(1)
    parent.update_column(:estimate_id, 598)
    assert_equal ['Vendor B', 'Sublet'], QboEstimateLineNote.for_issue(parent).map(&:note)
    assert_empty QboEstimateLineNote.for_issue(Issue.find(3))
  ensure
    Issue.where(id: 1).update_all(estimate_id: nil)
  end
end

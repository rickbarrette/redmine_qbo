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

# An estimate's sourcing history (QboEstimateJournal): what's written, and what changes on its lines
class QboEstimateJournalTest < ActiveSupport::TestCase
  include QboFakeServiceHelper
  fixtures :projects, :users, :issues, :trackers, :issue_statuses, :enumerations

  LABEL = 'Lift Kit — RC 2.5in kit'.freeze

  def setup
    QboEstimateLineNote.delete_all
    QboEstimateLineIssue.delete_all
    QboEstimateJournal.delete_all
    @user = User.find(2)
  end

  def estimate(lines = nil)
    qbo_estimate(lines: lines || [qbo_sales_line(1, 10, 'Labor', 2, 190, description: 'Install lift'),
                                  qbo_sales_line(2, 21, 'Parts:Lift Kit', 1, 900, description: 'RC 2.5in kit')])
  end

  def note(text, **options)
    QboEstimateLineNote.replace(estimate, { '2' => text }, user: @user, **options)
  end

  def tick(status, value, user: @user)
    QboEstimateLineNote.set_status(598, '2', status, value, user: user) { estimate }
  end

  def last_details
    QboEstimateJournal.order(:id).last.details
  end

  def test_note_changes_are_recorded
    note('Vendor A')
    assert_equal [{ 'number' => 2, 'line' => LABEL, 'property' => 'note', 'old' => nil, 'new' => 'Vendor A' }], last_details
    assert_equal @user, QboEstimateJournal.last.user

    # Saved again unchanged: nothing to record
    assert_no_difference('QboEstimateJournal.count') { note('Vendor A') }
    note('Vendor B')
    assert_equal ['Vendor A', 'Vendor B'], last_details.first.values_at('old', 'new')
    note('')
    assert_equal ['Vendor B', nil], last_details.first.values_at('old', 'new')
    assert_equal 3, QboEstimateJournal.count
  end

  def test_ticks_are_recorded
    tick('received', true)
    assert_equal [['ordered', true], ['received', true]], last_details.map { |d| d.values_at('property', 'new') }
    assert_no_difference('QboEstimateJournal.count') { tick('received', true) }
    # The line's record goes with its last tick, but its history stays
    tick('ordered', false)
    assert_equal 0, QboEstimateLineNote.count
    assert_equal [['ordered', false], ['received', false]], last_details.map { |d| d.values_at('property', 'new') }
  end

  def test_clearing_the_note_of_an_ordered_line_records_only_the_note
    note('Vendor A')
    tick('ordered', true)
    note('')
    assert_equal [['note', 'Vendor A', nil]], last_details.map { |d| d.values_at('property', 'old', 'new') }
  end

  def test_removed_line_keeps_its_note_in_the_history
    note('Vendor A')
    tick('ordered', true)
    QboEstimateLineNote.replace(estimate([qbo_sales_line(1, 10, 'Labor', 2, 190)]), {}, user: @user)
    assert_equal [{ 'number' => 2, 'line' => LABEL, 'property' => 'removed', 'old' => 'Vendor A', 'status' => 'ordered' }], last_details
  end

  # The number is the editor's, which leaves out a subtotal with nothing to total
  def test_line_numbers_match_the_editor
    doc = estimate([qbo_note_line(1, 'Subtotal: $0.00'), qbo_sales_line(2, 21, 'Parts:Lift Kit', 1, 900),
                    qbo_sales_line(3, 21, 'Parts:Shocks', 1, 200)])
    editor = RedmineQboBilling::EstimateWriter.form_from_remote(doc).lines.map(&:id)
    QboEstimateLineNote.replace(doc, { '3' => 'Vendor A' }, user: @user)
    assert_equal editor.index('3') + 1, last_details.first['number']
    QboEstimateLineNote.set_status(598, '2', 'ordered', true, user: @user) { doc }
    assert_equal [1, 'Lift Kit'], last_details.first.values_at('number', 'line')
  end

  # Logged before numbers were
  def test_entries_without_a_number
    helper = Class.new(ActionView::Base) { include Redmine::I18n; include QboEstimateHistoryHelper }.empty
    text = helper.sourcing_history_detail('line' => 'Lift <Kit>', 'property' => 'ordered', 'new' => true)
    assert_equal '<strong>Lift &lt;Kit&gt;</strong>: marked Ordered', text
  end

  def test_comment_is_saved_with_the_changes
    note('Vendor A', comment: ' Called them ')
    journal = QboEstimateJournal.last
    assert_equal ['Called them', 1], [journal.notes, journal.details.size]
    assert_equal 1, QboEstimateJournal.count
    # On its own
    note('Vendor A', comment: 'Back-ordered')
    assert_equal ['Back-ordered', []], [QboEstimateJournal.last.notes, QboEstimateJournal.last.details]
    assert_nil QboEstimateJournal.add(598, notes: ' ')
  end

  def test_changes_in_a_row_are_one_entry
    start = Time.utc(2026, 12, 29, 15)
    add = lambda do |minutes, user_id, notes = nil|
      QboEstimateJournal.create!(estimate_id: 598, user_id: user_id, notes: notes, created_at: start + minutes.minutes,
                                 details: notes ? [] : [{ 'line' => minutes.to_s, 'property' => 'ordered', 'new' => true }])
    end
    add.call(0, 2)
    add.call(1, 2)
    add.call(2, 3)
    add.call(3, 3, 'Called Vendor A')
    add.call(4, 3)
    add.call(20, 3)
    QboEstimateJournal.create!(estimate_id: 599, user_id: 3, notes: 'another estimate')

    entries = QboEstimateJournal.entries_for(598)
    assert_equal [%w[0 1], %w[2], [], %w[4], %w[20]], entries.map { |e| e.details.map { |d| d['line'] } }
    assert_equal start + 1.minute, entries.first.created_at
    assert_equal 'Called Vendor A', entries[2].notes
  end

  # ---- activity page ----

  def add(created_at, user_id: 2, estimate_id: 598, notes: nil, property: 'ordered')
    details = notes ? [] : [{ 'number' => 2, 'line' => LABEL, 'property' => property, 'new' => true }]
    QboEstimateJournal.create!(estimate_id: estimate_id, user_id: user_id, notes: notes, created_at: created_at, details: details)
  end

  def events(permission = :update_source_notes, from: nil, to: nil, **options)
    viewer = User.find(3)
    viewer.stubs(:allowed_to?).returns(false)
    viewer.stubs(:allowed_to?).with(permission, nil, global: true).returns(true)
    QboEstimateJournal.find_events('qbo_estimate_sourcing', viewer, from, to, options)
  end

  def test_activity_shows_changes_in_a_row_as_one_event
    start = Time.utc(2026, 12, 29, 15)
    add(start)
    add(start + 1.minute, estimate_id: 599)
    last = add(start + 2.minutes, property: 'received')
    note = add(start + 3.minutes, user_id: 3, notes: 'Called Vendor A')

    found = events
    assert_equal [note.id, last.id], found.first(2).map(&:id)
    assert_equal 3, found.size
    assert_equal "#{LABEL} (line 2): marked Ordered\n#{LABEL} (line 2): marked Received", found[1].event_description
    assert_equal [User.find(2), start + 2.minutes], [found[1].event_author, found[1].event_datetime]
    assert_equal 'Called Vendor A', found[0].event_description
    assert_equal({ controller: 'qbo_estimates', action: 'edit', id: 598, anchor: 'qbo-history' }, found[1].event_url)

    assert_equal [last.id], events(author: User.find(2)).map(&:id) - [found[2].id]
    assert_equal [note.id], events(limit: 1).map(&:id)
    assert_equal [note.id], events(from: start + 150.seconds, to: start + 1.day).map(&:id)
  end

  def test_activity_is_for_those_who_may_update_sourcing_notes
    add(Time.current)
    assert_equal 1, events(:write_estimates).size
    assert_empty events(:view_customers)
    assert_empty events(project: Project.find(1))
    assert_empty events(last_by_project: true)
  end

  def test_activity_title
    Estimate.where(id: 598).delete_all
    journal = add(Time.current)
    assert_equal 'Estimate sourcing', journal.event_title
    journal.estimate = Estimate.new(id: 598, doc_number: '1068', customer: Customer.new(name: 'Jane Customer'))
    assert_equal 'Estimate #1068 sourcing: Jane Customer', journal.event_title
  end

  def test_activity_text_of_a_note_and_a_removed_line
    text = ->(detail) { QboEstimateJournal.detail_text({ 'number' => 2, 'line' => 'Kit' }.merge(detail)) }
    assert_equal 'Kit (line 2): Source changed from A & B to C', text.call('property' => 'note', 'old' => 'A & B', 'new' => 'C')
    assert_equal 'Kit (line 2): line removed from the estimate (Ordered, A)',
                 text.call('property' => 'removed', 'old' => 'A', 'status' => 'ordered')
    assert_equal 'Kit: no longer Ordered', text.call('number' => nil, 'property' => 'ordered', 'new' => false)
  end

  def test_history_goes_with_an_estimate_deleted_in_quickbooks
    QboEstimateJournal.add(598, notes: 'x', user: @user)
    QboEstimateJournal.add(599, notes: 'y', user: @user)
    Estimate.remove_deleted_in_qbo([598])
    assert_equal [599], QboEstimateJournal.pluck(:estimate_id)
  end
end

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

class QboEstimatesControllerTest < Redmine::IntegrationTest
  include QboEditorTestHelper

  def estimate_params(extra = {})
    { customer_id: '9101', txn_date: '2026-11-20', email: 'jane@example.com', lines: line_params }.merge(extra)
  end

  def test_editor_needs_write_estimates
    login_with(:view_customers)
    get '/qbo_estimates/new'
    assert_response :forbidden
    post '/qbo_estimates', params: { estimate: estimate_params }
    assert_response :forbidden
    assert_empty @fake.created
  end

  def test_new_estimate
    login_with(:write_estimates)
    get '/qbo_estimates/new', params: { customer_id: 9101 }
    assert_response :success
    assert_select 'input[name=?][value=?]', 'estimate[customer_id]', '9101'
  end

  # From an issue: its customer, custom fields by name (a plugin's value first), and the plugins' lines
  def test_new_estimate_from_an_issue
    stub_company(custom_fields: [{ id: 1, name: 'Sales Rep' }, { id: 2, name: 'Unit' }, { id: 3, name: 'Mileage' }, { id: 4, name: 'Color' }])
    issue = Issue.find(1)
    issue.update_columns(customer_id: 9101)
    { 'mileage ' => '84250', 'Unit' => 'from the issue', 'Sales Rep' => 'Someone Else' }.each do |name, value|
      field = IssueCustomField.create!(name: name, field_format: 'string', is_for_all: true, trackers: Tracker.all)
      CustomValue.create!(customized: issue, custom_field: field, value: value)
    end
    listener = Class.new(Redmine::Hook::Listener) do
      def qbo_billing_field_defaults(context) = { '2' => "Unit #{context[:issues].map(&:id).join}" }
      def qbo_issue_estimate_lines(context) = ["2018 Jeep #{context[:issue].id}", nil]
    end
    login_with(:write_estimates)
    get '/qbo_estimates/new', params: { issue_id: 1 }
    assert_response :success
    assert_select 'input[name=?][value=?]', 'estimate[customer_id]', '9101'
    assert_select 'input[name=?][value=?]', 'estimate[custom_fields][2]', 'Unit 1'
    assert_select 'input[name=?][value=?]', 'estimate[custom_fields][3]', '84250'
    assert_select 'input[value=?]', 'Someone Else', 0
    lines = css_select('.qbo-estimate-lines tr.qbo-line textarea.qbo-line-description-input').map { |area| area.text.strip }
    assert_equal ['2018 Jeep 1', '', ''], lines.first(3)

    get '/qbo_estimates/new', params: { issue_id: 424242 }
    assert_response :not_found
  ensure
    Redmine::Hook.listeners.delete(listener)
    Redmine::Hook.clear_listeners_instances
  end

  def test_create
    login_with(:write_estimates)
    post '/qbo_estimates', params: { estimate: estimate_params }
    saved = @fake.created.first
    assert saved
    assert_redirected_to "/qbo_estimates/#{saved.id}/edit"
    assert_equal BigDecimal('240'), saved.line_items.first.amount
  end

  # Shows something about a saved estimate under its title (:view_qbo_estimate_header, e.g. its appointment)
  class HeaderListener < Redmine::Hook::ViewListener
    class << self
      attr_accessor :on
    end

    def view_qbo_estimate_header(context = {})
      self.class.on ? tag.div("#{context[:estimate_id]} #{context[:doc_number]} #{context[:customer_id]}", class: 'test-header') : ''
    end
  end

  def test_plugins_can_add_to_the_estimates_header
    HeaderListener.on = true
    login_with(:write_estimates, :write_invoices)
    @fake.add(estimate_doc)
    get '/qbo_estimates/598/edit'
    assert_select '.test-header', text: '598 1068 9101'
    ['/qbo_estimates/new', '/qbo_invoices/new'].each do |path|
      get path
      assert_response :success
      assert_select '.test-header', 0
    end
  ensure
    HeaderListener.on = false
  end

  def test_customers_phone_numbers_are_under_the_title
    login_with(:write_estimates)
    @fake.add(estimate_doc)
    get '/qbo_estimates/598/edit'
    assert_select '.qbo-estimate-phones', 0
    @customer.update_columns(phone_number: '4015550100', mobile_phone_number: '4015550101')
    get '/qbo_estimates/598/edit'
    assert_select '.qbo-estimate-phones a[href=?]', 'tel:4015550100', text: '(401) 555-0100'
    assert_select '.qbo-estimate-phones a[href=?]', 'tel:4015550101', text: '(401) 555-0101'
  end

  def test_invalid_form_is_shown_again
    login_with(:write_estimates)
    post '/qbo_estimates', params: { estimate: estimate_params(customer_id: '', lines: {}) }
    assert_response :unprocessable_entity
    assert_select '#errorExplanation', text: /#{Regexp.escape(I18n.t(:error_estimate_needs_customer))}/
    assert_empty @fake.created
  end

  def test_save_and_send_needs_send_estimates
    login_with(:write_estimates)
    post '/qbo_estimates', params: { estimate: estimate_params, save_and_send: '1' }
    assert_response :forbidden

    login_with(:send_estimates)
    post '/qbo_estimates', params: { estimate: estimate_params, save_and_send: '1' }
    assert_equal [[@fake.created.first.id, 'jane@example.com']], @fake.sent
  end

  def test_quickbooks_error_is_shown
    login_with(:write_estimates)
    @fake.define_singleton_method(:create) { |_doc| raise Quickbooks::IntuitRequestException, 'Business Validation Error' }
    post '/qbo_estimates', params: { estimate: estimate_params }
    assert_response :unprocessable_entity
    assert_select '#errorExplanation', text: /Business Validation Error/
  end

  # QuickBooks ends requests after 45 seconds (a 503 or 504): the save may have gone through, so say to check first
  def test_quickbooks_timeout_is_shown
    login_with(:write_estimates)
    @fake.define_singleton_method(:create) { |_doc| raise Quickbooks::ServiceUnavailable }
    post '/qbo_estimates', params: { estimate: estimate_params }
    assert_response :unprocessable_entity
    assert_select '#errorExplanation', text: /check QuickBooks first/
  end

  def test_edit_and_update
    login_with(:write_estimates)
    @fake.add(estimate_doc)
    get '/qbo_estimates/598/edit'
    assert_response :success
    assert_select '.qbo-estimate-sheet.qbo-locked', 0

    patch '/qbo_estimates/598', params: { estimate: estimate_params(sync_token: '3', lines: line_params(rate: '150')) }
    assert_redirected_to '/qbo_estimates/598/edit'
    assert_equal BigDecimal('300'), @fake.updated.first.line_items.first.amount
  end

  def test_stale_update_is_a_conflict
    login_with(:write_estimates)
    @fake.add(estimate_doc)
    patch '/qbo_estimates/598', params: { estimate: estimate_params(sync_token: '1') }
    assert_response :unprocessable_entity
    assert_select '#errorExplanation', text: /#{Regexp.escape(I18n.t(:error_estimate_changed_in_quickbooks))}/
  end

  def test_missing_estimate_redirects
    login_with(:write_estimates)
    get '/qbo_estimates/999/edit'
    assert_response :redirect
    assert_equal I18n.t(:notice_estimate_not_found), flash[:error]
  end

  # ---- estimates linked to an issue ----

  def test_linked_estimate_is_read_only_without_the_permission
    login_with(:write_estimates)
    @fake.add(estimate_doc)
    Issue.find(1).update_column(:estimate_id, 598)
    get '/qbo_estimates/598/edit'
    assert_select '.qbo-estimate-sheet.qbo-locked'
    assert_select '#qbo-unlock-estimate', 0
    # Asking to unlock without the permission changes nothing
    get '/qbo_estimates/598/edit', params: { unlock: 1 }
    assert_select '.qbo-estimate-sheet.qbo-locked'
    patch '/qbo_estimates/598', params: { estimate: estimate_params(sync_token: '3'), unlock: '1' }
    assert_response :unprocessable_entity
    assert_empty @fake.updated
  end

  def test_unlock_a_linked_estimate
    login_with(:write_estimates, :edit_linked_estimates)
    @fake.add(estimate_doc)
    Issue.find(1).update_column(:estimate_id, 598)
    get '/qbo_estimates/598/edit'
    assert_select 'a#qbo-unlock-estimate[href=?][data-confirm=?]', '/qbo_estimates/598/edit?unlock=1',
                  I18n.t(:text_unlock_estimate_confirmation)

    get '/qbo_estimates/598/edit', params: { unlock: 1 }
    assert_select '.qbo-estimate-sheet.qbo-locked', 0
    assert_select 'input[type=hidden][name=unlock][value="1"]'
    assert_select '.qbo-estimate-notice', text: /#{Regexp.escape(I18n.t(:text_estimate_unlocked))}/

    patch '/qbo_estimates/598', params: { estimate: estimate_params(sync_token: '3', lines: line_params(rate: '150')), unlock: '1' }
    assert_redirected_to '/qbo_estimates/598/edit'
    assert_equal BigDecimal('300'), @fake.updated.first.line_items.first.amount
    assert_equal 598, Issue.find(1).estimate_id
  end

  def test_billed_estimate_cannot_be_unlocked
    login_with(:write_estimates, :edit_linked_estimates)
    @fake.add(estimate_doc(status: 'Closed'))
    Issue.find(1).update_column(:estimate_id, 598)
    get '/qbo_estimates/598/edit', params: { unlock: 1 }
    assert_select '.qbo-estimate-sheet.qbo-locked'
    patch '/qbo_estimates/598', params: { estimate: estimate_params(sync_token: '3'), unlock: '1' }
    assert_response :unprocessable_entity
    assert_empty @fake.updated
  end

  # ---- sourcing notes (Redmine only) ----

  def test_sourcing_notes_are_saved_with_the_estimate_and_not_sent_to_quickbooks
    QboEstimateLineNote.delete_all
    login_with(:write_estimates)
    lines = line_params.merge('1' => { item_id: '21', item_name: 'Lift Kit', quantity: '1', rate: '900', taxable: '1',
                                       description: 'RC 2.5in kit', source_note: 'Vendor A, #12345, ETA Thu' })
    post '/qbo_estimates', params: { estimate: estimate_params(lines: lines) }
    saved = @fake.created.first
    assert_redirected_to "/qbo_estimates/#{saved.id}/edit"
    assert_equal({ saved.line_items[1].id.to_s => 'Vendor A, #12345, ETA Thu' }, QboEstimateLineNote.for_estimate(saved.id))
    assert saved.line_items.none? { |line| line.description.to_s.include?('Vendor A') }
    assert_not_includes saved.private_note.to_s, 'Vendor A'

    get "/qbo_estimates/#{saved.id}/edit"
    assert_select '.qbo-line-source-open textarea.qbo-line-source-input', text: 'Vendor A, #12345, ETA Thu'
    assert_select '.qbo-source-notes-box', 0

    # Cleared in the editor: gone
    edit = lines.merge('0' => lines['0'].merge(id: saved.line_items[0].id),
                       '1' => lines['1'].merge(id: saved.line_items[1].id, source_note: ''))
    patch "/qbo_estimates/#{saved.id}", params: { estimate: estimate_params(sync_token: saved.sync_token.to_s, lines: edit) }
    assert_redirected_to "/qbo_estimates/#{saved.id}/edit"
    assert_empty QboEstimateLineNote.for_estimate(saved.id)
  end

  def test_duplicate_copies_sourcing_notes
    QboEstimateLineNote.delete_all
    login_with(:write_estimates)
    @fake.add(estimate_doc)
    QboEstimateLineNote.create!(estimate_id: 598, line_id: '2', note: 'Sublet to Shop C')
    get '/qbo_estimates/new', params: { duplicate: 598 }
    assert_select 'textarea.qbo-line-source-input', text: 'Sublet to Shop C'
  end

  # Linked estimates are locked, but parts are sourced once the work starts: the lines' sourcing notes stay usable
  # on the locked editor, and Save sourcing notes saves only them
  def test_locked_estimate_sourcing_notes
    QboEstimateLineNote.delete_all
    login_with(:write_estimates)
    @fake.add(estimate_doc)
    Issue.find(1).update_column(:estimate_id, 598)
    get '/qbo_estimates/598/edit'
    assert_select '.qbo-estimate-sheet.qbo-locked' do
      assert_select 'fieldset.qbo-lock[disabled]', 2
      assert_select 'tr.qbo-line textarea.qbo-line-description-input[disabled]'
      assert_select 'tr.qbo-line input.qbo-line-rate-input[disabled]'
      assert_select 'tr.qbo-line textarea.qbo-line-source-input:not([disabled])[name=?]', 'estimate[lines][0][source_note]'
      assert_select 'tr.qbo-line input[type=hidden]:not([disabled])[name=?][value="2"]', 'estimate[lines][0][id]'
    end
    assert_select 'input[type=submit][name=save]', 0
    assert_select 'input#qbo-save-source-notes[formaction=?]', '/qbo_estimates/598/source_notes'
    assert_select '.qbo-source-notes-box', 0

    # As the locked editor posts it: only the ids and notes (the rest is disabled)
    patch '/qbo_estimates/598/source_notes', params: { estimate: { lines: { '0' => { id: '2', source_note: 'Vendor A' } } },
                                                       save_source_notes: 'Save sourcing notes' }
    assert_redirected_to '/qbo_estimates/598/edit'
    assert_equal({ '2' => 'Vendor A' }, QboEstimateLineNote.for_estimate(598))
    assert_empty @fake.updated

    get '/qbo_estimates/598/edit'
    assert_select '.qbo-line-source-open textarea.qbo-line-source-input', text: 'Vendor A'
    # Cleared: gone
    patch '/qbo_estimates/598/source_notes', params: { estimate: { lines: { '0' => { id: '2', source_note: '' } } } }
    assert_empty QboEstimateLineNote.for_estimate(598)

    # Not on the work order: the estimate's parts may not all be for its job
    get '/issues/1'
    assert_response :success
    assert_select 'body', text: /Vendor A/, count: 0
  end

  def test_parts_sheet
    login_with(:write_estimates)
    @fake.add(estimate_doc)
    get '/qbo_estimates/598/edit'
    assert_select 'a[href=?]', '/qbo_estimates/598/parts_sheet'
    get '/qbo_estimates/598/parts_sheet'
    assert_response :success
    assert_equal 'application/pdf', response.media_type
    assert response.body.start_with?('%PDF')
  end

  def test_parts_sheet_needs_write_estimates
    login_with(:view_customers)
    @fake.add(estimate_doc)
    get '/qbo_estimates/598/parts_sheet'
    assert_response :forbidden
  end

  def test_sourcing_notes_need_write_estimates
    login_with(:view_customers)
    @fake.add(estimate_doc)
    patch '/qbo_estimates/598/source_notes', params: { estimate: { lines: { '0' => { id: '2', source_note: 'Vendor A' } } } }
    assert_response :forbidden
  end

  # ---- Ordered / Received (Redmine only, saved as ticked) ----

  def parts_estimate_doc
    estimate_doc(lines: [qbo_sales_line(2, 10, 'Labor', 2, 120, description: 'Install lift kit'),
                         qbo_sales_line(3, 21, 'Parts:Lift Kit', 1, 900, description: 'RC 2.5in kit')])
  end

  def tick(line_id, status, value)
    patch '/qbo_estimates/598/part_status', params: { line_id: line_id, status: status, value: value }, xhr: true, as: :json
  end

  def test_part_lines_get_ordered_and_received_boxes
    QboEstimateLineNote.delete_all
    login_with(:write_estimates)
    @fake.add(parts_estimate_doc)
    get '/qbo_estimates/598/edit'
    assert_select 'tr[data-part-line="3"] .qbo-part-check[data-status=ordered][data-url=?]', '/qbo_estimates/598/part_status'
    assert_select 'tr[data-part-line="3"] .qbo-part-check[data-status=received]'
    assert_select 'tr[data-part-line="3"] .qbo-part-check[name]', 0
    # Not labor, not the new-line template
    assert_select 'tr[data-part-line="2"]', 0
    assert_select '#qbo-estimate-line-template', text: /qbo-part-check/, count: 0

    tick('3', 'received', '1')
    assert_response :success
    json = response.parsed_body
    assert_equal ['3', 'received', true, true], json.values_at('line_id', 'status', 'ordered', 'received')
    assert_match(/\AReceived by John Smith/, json['received_title'])
    assert_empty @fake.updated

    get '/qbo_estimates/598/edit'
    assert_select 'tr.qbo-part-received[data-part-line="3"]' do
      assert_select '.qbo-part-check[data-status=received][checked]'
      assert_select '.qbo-part-badge-received[title^=?]', 'Received by John Smith'
    end

    tick('3', 'ordered', '0')
    assert_equal [nil, false, false], response.parsed_body.values_at('status', 'ordered', 'received')
    assert_equal 0, QboEstimateLineNote.count
  end

  def test_locked_estimate_boxes
    QboEstimateLineNote.delete_all
    login_with(:write_estimates)
    @fake.add(parts_estimate_doc)
    Issue.find(1).update_column(:estimate_id, 598)
    get '/qbo_estimates/598/edit'
    assert_select '.qbo-locked tr[data-part-line="3"] .qbo-part-check:not([disabled])', 2
    assert_select 'tr[data-part-line="2"]', 0

    tick('3', 'ordered', '1')
    assert_response :success
    get '/issues/1'
    assert_select '.qbo-part-badge', 0
  ensure
    Issue.where(id: 1).update_all(estimate_id: nil)
  end

  def test_part_status_errors
    QboEstimateLineNote.delete_all
    login_with(:write_estimates)
    @fake.add(parts_estimate_doc)
    tick('3', 'shipped', '1')
    assert_response :unprocessable_entity
    tick('42', 'ordered', '1')
    assert_response :not_found
    assert_equal 0, QboEstimateLineNote.count
  end

  # Tells plugins when a part is received; whether they all are is read from QuickBooks only when asked
  def test_part_received_hook
    QboEstimateLineNote.delete_all
    RedmineQboBilling::ServiceItems.stubs(:ids).returns(['30'])
    calls = []
    listener = Class.new(Redmine::Hook::Listener) do
      define_method(:qbo_estimate_part_received) do |context|
        calls << [context[:estimate_id], context[:all_received].call]
        calls.last.last ? 'All in' : nil
      end
    end
    login_with(:write_estimates)
    @fake.add(estimate_doc(lines: [qbo_sales_line(2, 10, 'Labor', 2, 120), qbo_sales_line(3, 21, 'Parts:Lift Kit', 1, 900),
                                   qbo_sales_line(4, 22, 'Shocks', 4, 89), qbo_sales_line(5, 30, 'Alignment', 1, 200)]))
    # A service has no boxes
    get '/qbo_estimates/598/edit'
    assert_equal %w[3 4], css_select('tr[data-part-line]').map { |row| row['data-part-line'] }

    tick('3', 'received', '1')
    assert_equal [], response.parsed_body['messages']
    tick('4', 'ordered', '1')
    assert_equal [['598', false]], calls
    tick('4', 'received', '1')
    assert_equal ['All in'], response.parsed_body['messages']
    # Already received, or unticked: nothing new to tell
    tick('4', 'received', '1')
    tick('4', 'received', '0')
    assert_equal [['598', false], ['598', true]], calls

    # QuickBooks fails: the tick is kept, and the user told
    RedmineQboBilling::EstimateWriter.stubs(:all_parts_received?).raises(Quickbooks::IntuitRequestException, 'down')
    tick('4', 'received', '1')
    assert_response :success
    assert response.parsed_body['received']
    assert_match(/couldn't be checked/, response.parsed_body['messages'].first)
  ensure
    Redmine::Hook.listeners.delete(listener)
    Redmine::Hook.clear_listeners_instances
  end

  def test_part_status_needs_write_estimates
    login_with(:view_customers)
    @fake.add(parts_estimate_doc)
    tick('3', 'ordered', '1')
    assert_response :forbidden
  end

  # ---- sourcing history (QboEstimateJournal) ----

  def add_journal(text)
    post '/qbo_estimates/598/add_journal', params: { journal_notes: text }, xhr: true
  end

  def test_sourcing_history
    QboEstimateLineNote.delete_all
    QboEstimateJournal.delete_all
    login_with(:write_estimates)
    @fake.add(parts_estimate_doc)
    get '/qbo_estimates/new'
    assert_select '#qbo-history', 0
    get '/qbo_estimates/598/edit'
    assert_select '#qbo-history .nodata'
    # Outside the estimate's form, but sent with it
    assert_select '#qbo-estimate-form #qbo-history', 0
    assert_select 'textarea.wiki-edit[name=journal_notes][form=qbo-estimate-form]:not([disabled])'
    assert_select '#qbo-history script', text: /jsToolBar.*qbo-history-notes/

    add_journal('Called <b>Vendor A</b>')
    assert_response :success
    assert_includes response.parsed_body['history'], 'Called'
    assert_not_includes response.parsed_body['history'], '<script'

    # Saving the notes sends the box too; a tick answers the history to show
    patch '/qbo_estimates/598/source_notes', params: { estimate: { lines: { '1' => { id: '3', source_note: '<script>A</script>' } } },
                                                       journal_notes: 'Ordering today' }
    tick('3', 'ordered', '1')
    assert_includes response.parsed_body['history'], 'marked Ordered'
    assert_empty @fake.updated

    get '/qbo_estimates/598/edit'
    assert_select '.qbo-history-entry', 3
    assert_select '.qbo-history-entry:nth-of-type(2)' do
      assert_select 'li', text: '#2 Lift Kit — RC 2.5in kit: Source set to <script>A</script>'
      assert_select 'li i', text: '<script>A</script>'
      assert_select '.wiki', text: 'Ordering today'
    end
    assert_select '.qbo-history-entry script', 0
    assert_select '#qbo-history h4', text: /John Smith/
  end

  def test_saving_the_estimate_adds_to_its_history
    QboEstimateLineNote.delete_all
    QboEstimateJournal.delete_all
    login_with(:write_estimates)
    @fake.add(estimate_doc)
    # Not saved: the text is shown again, and nothing is added
    patch '/qbo_estimates/598', params: { estimate: estimate_params(sync_token: '0'), journal_notes: 'Called Vendor A' }
    assert_response :unprocessable_entity
    assert_select 'textarea[name=journal_notes]', text: 'Called Vendor A'
    assert_equal 0, QboEstimateJournal.count

    patch '/qbo_estimates/598', params: { estimate: estimate_params(sync_token: '3'), journal_notes: 'Called Vendor A' }
    assert_redirected_to '/qbo_estimates/598/edit'
    assert_equal ['Called Vendor A'], QboEstimateJournal.where(estimate_id: 598).pluck(:notes)
  end

  def test_sourcing_history_errors_and_permissions
    QboEstimateJournal.delete_all
    login_with(:view_customers)
    @fake.add(parts_estimate_doc)
    add_journal('Called')
    assert_response :forbidden

    login_with(:update_source_notes)
    add_journal(' ')
    assert_response :unprocessable_entity
    assert_equal 0, QboEstimateJournal.count
    add_journal('Called')
    assert_response :success
    post '/qbo_estimates/424242/add_journal', params: { journal_notes: 'Called' }, xhr: true
    assert_response :unprocessable_entity
    assert response.parsed_body['error'].present?
    assert_equal 1, QboEstimateJournal.count
  end

  # ---- Update estimate sourcing notes, without Write estimates ----

  def test_source_notes_editor_gets_a_read_only_editor
    QboEstimateLineNote.delete_all
    login_with(:update_source_notes)
    @fake.add(parts_estimate_doc)
    get '/qbo_estimates/598/edit'
    assert_response :success
    assert_select '.qbo-estimate-sheet.qbo-locked'
    assert_select 'p.warning', text: /can't change this estimate/

    # Linked to an issue: still only the read-only notice (no Duplicate it, no Unlock)
    Issue.find(2).update_column(:estimate_id, 598)
    get '/qbo_estimates/598/edit'
    assert_select '.qbo-estimate-notice', 0
    assert_select 'p.warning', text: /can't change this estimate/
    Issue.find(2).update_column(:estimate_id, nil)
    assert_select 'input[type=submit][name=save]', 0
    assert_select 'a[href=?]', '/qbo_estimates/new?duplicate=598', 0
    assert_select 'a[href=?]', '/qbo_estimates/598/parts_sheet'
    assert_select '.qbo-locked tr[data-part-line="3"] .qbo-part-check', 2
    assert_select 'input#qbo-save-source-notes'

    patch '/qbo_estimates/598/source_notes', params: { estimate: { lines: { '0' => { id: '2' }, '1' => { id: '3', source_note: 'Vendor A' } } } }
    assert_redirected_to '/qbo_estimates/598/edit'
    tick('3', 'ordered', '1')
    assert_response :success
    assert_equal({ '3' => 'Vendor A' }, QboEstimateLineNote.for_estimate(598))
    get '/qbo_estimates/598/parts_sheet'
    assert_response :success

    # The estimate itself stays out of reach
    patch '/qbo_estimates/598', params: { estimate: estimate_params(sync_token: '3') }
    assert_response :forbidden
    get '/qbo_estimates/new'
    assert_response :forbidden
    assert_empty @fake.updated
  end

  # Their estimate links open the editor
  def test_source_notes_editor_links
    QboEstimateLineNote.delete_all
    login_with(:update_source_notes, :view_issues)
    @fake.add(parts_estimate_doc)
    local_customer
    Estimate.where(id: 598).delete_all
    Estimate.create!(id: 598, doc_number: '1068', customer_id: 9101)
    Issue.find(1).update_column(:estimate_id, 598)
    QboEstimateLineNote.create!(estimate_id: 598, line_id: '3', note: 'Vendor A')
    get '/issues/1'
    assert_select 'a.qbo-estimate-open-link[href=?]', '/qbo_estimates/598/edit'

    Role.find(1).remove_permission!(:update_source_notes)
    get '/issues/1'
    assert_select 'a.qbo-estimate-open-link', 0
  ensure
    Issue.where(id: 1).update_all(estimate_id: nil)
  end

  # ---- status ----

  def test_update_status
    @fake.add(estimate_doc)
    login_with(:write_estimates)
    get '/qbo_estimates/598/edit'
    assert_select 'a[data-method=patch][href*=?]', '/qbo_estimates/598/update_status', 2
    patch '/qbo_estimates/598/update_status', params: { status: 'Rejected', back_url: '/qbo_drafts' }
    assert_redirected_to '/qbo_drafts'
    assert_equal I18n.t(:notice_estimate_status_changed, number: '1068', status: 'Rejected'), flash[:notice]
    assert_equal 'Rejected', @fake.updated.last.txn_status

    @fake.add(estimate_doc.tap { |doc| doc.txn_status = 'Closed' })
    get '/qbo_estimates/598/edit'
    assert_select 'a[href*=?]', 'update_status', 0
    patch '/qbo_estimates/598/update_status', params: { status: 'Pending' }
    assert_redirected_to '/qbo_estimates/598/edit'
    assert flash[:error].present?
  end

  def test_estimate_page_switches_follow_ups
    @fake.add(estimate_doc)
    Estimate.where(id: 598).delete_all
    local = Estimate.new(id: 598, doc_number: '1068', txn_status: 'Pending', txn_date: Date.today)
    local.skip_qbo_push = true
    local.save!
    login_with(:write_estimates)
    with_settings(plugin_redmine_qbo: Setting.plugin_redmine_qbo.merge('follow_up_estimates' => '1')) do
      get '/qbo_estimates/598/edit'
      assert_select 'a[data-method=patch][data-confirm][href*=?]', 'update_follow_up?follow_up=0', text: /No follow-up needed/
      RedmineQboBilling::EstimateFollowUps.skip(598)
      get '/qbo_estimates/598/edit'
      assert_select 'a[data-method=patch][href*=?]', 'update_follow_up?follow_up=1', text: /Follow up again/
    end
    get '/qbo_estimates/598/edit'
    assert_select 'a[href*=?]', 'update_follow_up', 0
  ensure
    Estimate.where(id: 598).delete_all
  end

  def test_update_status_needs_write_estimates
    @fake.add(estimate_doc)
    login_with(:view_customers)
    patch '/qbo_estimates/598/update_status', params: { status: 'Rejected' }
    assert_response :forbidden
    assert_empty @fake.updated
  end

  # ---- duplicates, drafts, emails ----

  def test_duplicate
    login_with(:write_estimates)
    @fake.add(estimate_doc)
    get '/qbo_estimates/new', params: { duplicate: 598 }
    assert_response :success
    assert_select '.flash.notice', text: /1068/
  end

  def test_drafts
    login_with(:write_estimates)
    post '/qbo_estimates', params: { estimate: estimate_params(customer_id: '9101', lines: line_params), save_draft: '1' }
    draft = QboDraft.last
    assert_redirected_to "/qbo_estimates/new?draft_id=#{draft.id}"
    assert_equal [9101, 2], [draft.customer_id, draft.user_id]
    get "/qbo_estimates/new?draft_id=#{draft.id}"
    assert_response :success

    # Saving to QuickBooks deletes the draft
    post '/qbo_estimates', params: { estimate: estimate_params, draft_id: draft.id }
    assert_not QboDraft.exists?(draft.id)

    get '/qbo_estimates/new', params: { draft_id: draft.id }
    assert_redirected_to '/qbo_drafts'
  end

  def test_send_email
    login_with(:write_estimates)
    @fake.add(estimate_doc)
    post '/qbo_estimates/598/send_email', params: { email: 'jane@example.com' }
    assert_response :forbidden
    login_with(:send_estimates)
    post '/qbo_estimates/598/send_email', params: { email: 'jane@example.com' }
    assert_redirected_to '/qbo_estimates/598/edit'
    assert_equal [%w[598 jane@example.com]], @fake.sent
  end

  def test_new_marks_a_tax_exempt_customer
    login_with(:write_estimates)
    Customer.find(9101).update_column(:taxable, false)
    get '/qbo_estimates/new', params: { customer_id: 9101 }
    assert_select '#qbo-estimate-form[data-customer-taxable=?]', 'false'
    assert_select '#qbo-customer-tax-exempt:not([hidden])'
    Customer.find(9101).update_column(:taxable, true)
    get '/qbo_estimates/new', params: { customer_id: 9101 }
    assert_select '#qbo-customer-tax-exempt[hidden]'
  end

  # ---- editor lookups ----

  def test_customer_info
    login_with(:write_estimates)
    get '/qbo_estimates/customer_info', params: { customer_id: 9101 }
    assert_equal 'Jane Customer', JSON.parse(response.body)['name']
    assert_equal true, JSON.parse(response.body)['taxable']
    get '/qbo_estimates/customer_info', params: { customer_id: 424_242 }
    assert_response :not_found
    get '/qbo_estimates/customer_info', params: { customer_id: 9101, document: 'invoice' }
    assert JSON.parse(response.body).key?('open_issues_html')
  end

  def test_items_search
    Item.where(id: [9701, 9702]).delete_all
    [[9701, 'Labor', true], [9702, 'Lab coat', false]].each do |id, name, active|
      Item.new(id: id, name: name, description: '', unit_price: 120, active: active, type: 'Service')
          .tap { |i| i.skip_qbo_push = true }.save!
    end
    login_with(:write_invoices)
    get '/qbo_estimates/items', params: { q: 'lab' }
    assert_equal [9701], JSON.parse(response.body).map { |i| i['id'] }
  end

  def test_refresh_company_is_admin_only
    login_with(:write_estimates)
    post '/qbo_estimates/refresh_company'
    assert_response :forbidden
    reset!
    log_user('admin', 'admin')
    RedmineQboBilling::Company.expects(:refresh!)
    post '/qbo_estimates/refresh_company'
    assert_response :redirect
  end

  # ---- issues from an estimate ----

  def test_issues_from_an_estimate
    Estimate.where(id: 598).delete_all
    Estimate.create!(id: 598, doc_number: '1068', customer_id: 9101)
    Estimate.any_instance.stubs(:line_items).returns([qbo_sales_line(2, 10, 'Labor', 2, 120, description: 'Install lift kit')])
    Setting.stubs(:plugin_redmine_qbo).returns('issue_default_project_id' => '1')
    @fake.add(estimate_doc)

    login_with(:write_estimates)
    get '/qbo_estimates/598/issues_preview'
    assert_response :forbidden

    login_with(:create_estimate_issues, :add_issues)
    get '/qbo_estimates/598/issues_preview'
    assert_response :success

    post '/qbo_estimates/598/create_issues', params: { project_id: 1, lines: { '2' => { selected: '1', tracker_id: '1' } } }
    assert_redirected_to '/qbo_estimates/598/edit'
    issue = Issue.where(estimate_id: 598).last
    assert_equal 'Install Lift Kit', issue.subject
    # The work is going ahead: the estimate is accepted
    assert_equal 'Accepted', @fake.updated.last.txn_status
  end

  def test_create_issues_with_nothing_selected
    Estimate.where(id: 598).delete_all
    Estimate.create!(id: 598, doc_number: '1068', customer_id: 9101)
    Estimate.any_instance.stubs(:line_items).returns([qbo_sales_line(2, 10, 'Labor', 2, 120, description: 'Install')])
    login_with(:create_estimate_issues, :add_issues)
    post '/qbo_estimates/598/create_issues', params: { project_id: 1, lines: {} }
    assert_response :unprocessable_entity
  end

  def test_issues_preview_suggests_templates_and_lists_parts
    Estimate.where(id: 598).delete_all
    Estimate.create!(id: 598, doc_number: '1068', customer_id: 9101)
    Estimate.any_instance.stubs(:line_items).returns([
      qbo_sales_line(2, 31, 'Sales', 1, 315, description: 'Running boards'),
      qbo_sales_line(3, 10, 'Labor', 2, 190, description: 'Install side steps'),
      qbo_sales_line(4, 32, 'Sales', 1, 99, description: 'Light bar'),
      qbo_sales_line(5, 10, 'Labor', 1, 190, description: 'Install light bar')
    ])
    Setting.stubs(:plugin_redmine_qbo).returns('issue_default_project_id' => '1', 'issue_default_tracker_id' => '1')
    option = RedmineQboBilling::IssueTemplateSupport::Option
    RedmineQboBilling::IssueTemplateSupport.stubs(:enabled_for?).returns(true)
    RedmineQboBilling::IssueTemplateSupport.stubs(:templates_for).returns([
      option.new(key: 'project:1', title: 'Default', tracker_id: 1, is_default: true, group: 'project', match_phrases: []),
      option.new(key: 'project:2', title: 'Side Steps', tracker_id: 2, is_default: false, group: 'project',
                 match_phrases: ['side steps', 'running boards'])
    ])

    login_with(:create_estimate_issues, :add_issues)
    get '/qbo_estimates/598/issues_preview'
    assert_response :success
    # Install side steps: matched template and its tracker
    assert_select 'select[name="lines[3][tracker_id]"] option[selected][value="2"]'
    assert_select 'select[name="lines[3][template]"] option[selected][value="project:2"]'
    # Install light bar: no match, the tracker's default template
    assert_select 'select[name="lines[5][template]"] option[selected][value="project:1"]'
    assert_select '.estimate-line-parts', text: /1 × Sales/
    # Parts first, then two labor lines with no subtotal between them
    assert_select '.estimate-parts-ambiguous'
  end

  def test_create_issues_link_hides_once_every_labor_line_has_an_issue
    Estimate.where(id: 598).delete_all
    Estimate.create!(id: 598, doc_number: '1068', customer_id: 9101)
    Estimate.any_instance.stubs(:line_items).returns([qbo_sales_line(2, 10, 'Labor', 2, 120, description: 'Install lift kit')])
    @fake.add(estimate_doc)

    login_with(:write_estimates, :create_estimate_issues, :add_issues)
    get '/qbo_estimates/598/edit'
    assert_select 'a[href=?]', '/qbo_estimates/598/issues_preview'

    post '/qbo_estimates/598/create_issues', params: { project_id: 1, lines: { '2' => { selected: '1', tracker_id: '1' } } }
    get '/qbo_estimates/598/edit'
    assert_response :success
    assert_select 'a[href=?]', '/qbo_estimates/598/issues_preview', 0
  end
end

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

# The parts order sheet (RedmineQboBilling::PartsSheetPdf)
class PartsSheetPdfTest < ActiveSupport::TestCase
  include QboFakeServiceHelper
  fixtures :users

  Line = RedmineQboBilling::EstimateForm::Line
  Sheet = RedmineQboBilling::PartsSheetPdf

  def form
    RedmineQboBilling::EstimateForm.new(id: '598', doc_number: '1068', customer_name: 'Jane Customer', lines: [
      Line.new(item_id: '10', item_name: 'Labor', description: 'Install lift', quantity: '3', rate: '190'),
      Line.new(item_id: '21', item_name: 'Parts:Lift Kit', description: 'RC 2.5in kit', quantity: '', rate: '900',
               source_note: 'Vendor A, #RC-12345'),
      Line.new(description: 'Customer supplies wheels'),
      Line.new(kind: Line::SUBTOTAL),
      Line.new(item_id: '22', item_name: 'Shocks', description: 'Bilstein 5100', quantity: '4', rate: '89')
    ])
  end

  def setup
    install_fake_quickbooks
    replace_class_method(RedmineQboBilling::LaborItems, :ids) { |*| ['10'] }
  end

  def test_parts_leave_out_labor_notes_and_subtotals
    parts = Sheet.parts(form)
    assert_equal [['1', 'Lift Kit', 'Vendor A, #RC-12345'], ['4', 'Shocks', nil]],
                 parts.map { |p| [p.quantity, p.name, p.note] }
  end

  # The settings' services aren't parts; QuickBooks' type doesn't matter
  def test_parts_leave_out_the_chosen_services
    Setting.stubs(:plugin_redmine_qbo).returns('service_item_ids' => ['', '22'])
    assert_equal ['Lift Kit'], Sheet.parts(form).map(&:name)
    Setting.stubs(:plugin_redmine_qbo).returns({})
    Item.any_instance.stubs(:type).returns('Service')
    assert_equal ['Lift Kit', 'Shocks'], Sheet.parts(form).map(&:name)
  end

  def test_service_choices
    Item.where(id: [9301, 9302, 9303, 10]).delete_all
    now = Time.current
    Item.insert_all([[9301, 'Alignment', true], [9302, 'Old service', false], [9303, 'Old part', false], [10, 'Labor', true]].map do |id, name, active|
      { id: id, name: name, description: '', type: 'Service', active: active, created_at: now, updated_at: now }
    end)
    Setting.stubs(:plugin_redmine_qbo).returns('service_item_ids' => ['9302'], 'labor_item_ids' => ['10'])
    names = RedmineQboBilling::ServiceItems.choices.map(&:name)
    assert_equal ['Alignment', 'Old service'], names & ['Alignment', 'Old service', 'Old part', 'Labor']
  ensure
    Item.where(id: [9301, 9302, 9303, 10]).delete_all
  end

  def test_parts_carry_their_ordered_and_received
    QboEstimateLineNote.delete_all
    sheet_form = form
    sheet_form.lines[1].id = '2'
    sheet_form.lines[4].id = '5'
    ordered = Time.utc(2026, 12, 14, 15)
    QboEstimateLineNote.create!(estimate_id: 598, line_id: '2', ordered_at: ordered, received_at: ordered + 1.day)
    parts = Sheet.parts(sheet_form)
    assert_equal [[ordered, ordered + 1.day], [nil, nil]], parts.map { |p| [p.ordered_at, p.received_at] }

    pdf = Sheet.new(sheet_form, url: 'http://example.net/qbo_estimates/598/edit', user: User.find(2),
                    stamps: ['SCHEDULED Thu Dec 18, 8:00 AM']).render
    assert pdf.start_with?('%PDF')
  ensure
    QboEstimateLineNote.delete_all
  end

  def test_hook_stamps
    listener = Class.new(Redmine::Hook::Listener) do
      def qbo_parts_sheet_stamps(context)
        context[:estimate_id] == '598' ? ['  SCHEDULED  Thu  ', nil, ''] : nil
      end
    end
    assert_equal ['SCHEDULED Thu'], Sheet.hook_stamps(form)
  ensure
    Redmine::Hook.listeners.delete(listener)
    Redmine::Hook.clear_listeners_instances
  end

  def test_renders_a_pdf
    sheet = Sheet.new(form, url: 'http://example.net/qbo_estimates/598/edit', user: User.find(2))
    pdf = sheet.render
    assert pdf.start_with?('%PDF')
    assert_equal 'parts 1068.pdf', sheet.filename
  end
end

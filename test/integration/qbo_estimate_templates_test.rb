require File.expand_path('../test_helper', __dir__)

# Estimate templates (QboEstimateTemplate): saved from the editor, priced today when used
class QboEstimateTemplatesTest < Redmine::IntegrationTest
  include QboEditorTestHelper

  def setup
    QboEstimateTemplate.delete_all
    Item.where(id: [9701, 9702, 9703]).delete_all
    @labor = item(9701, 'Labor', 120)
    @pads = item(9702, 'Brake pads', 80)
    @old = item(9703, 'Old rotor', 50)
  end

  def item(id, name, price)
    Item.new(id: id, name: name, description: '', unit_price: price, active: true, type: 'Service')
        .tap { |i| i.skip_qbo_push = true }.tap(&:save!)
  end

  def editor_lines
    {
      '1' => { item_id: '9701', item_name: 'Labor', description: 'Front brakes', quantity: '2', rate: '120', taxable: '0' },
      # Typed in on purpose: stays as saved
      '2' => { item_id: '9702', item_name: 'Brake pads', description: 'Pads', quantity: '1', rate: '65', taxable: '1' },
      '3' => { item_id: '9703', item_name: 'Old rotor', description: 'Rotor', quantity: '2', rate: '50', taxable: '1' },
      '4' => { kind: 'subtotal' },
      '5' => { item_name: '', description: '', quantity: '', rate: '' }
    }
  end

  def save_template(name = 'Front brakes', overwrite: nil)
    post '/qbo_estimate_templates', params: { template_name: name, overwrite: overwrite,
                                              estimate: { customer_memo: 'Thanks!', private_note: 'Check rotors',
                                                          lines: editor_lines } }, as: :json
  end

  def test_templates_need_write_estimates
    login_with(:write_invoices)
    get '/qbo_estimate_templates'
    assert_response :forbidden
    save_template
    assert_response :forbidden
  end

  def test_save_and_use_at_todays_prices
    login_with(:write_estimates)
    save_template
    assert_response :success
    template = QboEstimateTemplate.find_by!(name: 'Front brakes')
    assert_equal 4, template.stored['lines'].size

    # Prices change; one product is retired
    @labor.update_columns(unit_price: 135)
    @pads.update_columns(unit_price: 90)
    @old.update_columns(active: false)

    get "/qbo_estimate_templates/#{template.id}", as: :json
    data = JSON.parse(response.body)
    assert_equal ['135', '65', '50', ''], data['lines'].map { |l| l['rate'] }
    assert_equal ['9701', '9702', nil, nil], data['lines'].map { |l| l['item_id'] }
    assert_equal ['Old rotor'], data['missing_items']
    assert_equal 'Thanks!', data['customer_memo']

    get '/qbo_estimate_templates'
    assert_response :success
    assert_select 'td', text: '$435.00' # 2 × 135 + 65 + 2 × 50

    get '/qbo_estimates/new', params: { template_id: template.id, customer_id: 9101 }
    assert_response :success
    assert_select 'input[name$="[rate]"][value="135"]'
    assert_select 'textarea#qbo_estimate_customer_memo', text: 'Thanks!'
    assert_select '.flash.warning', text: /Old rotor/
  end

  def test_a_taken_name_is_replaced_only_when_confirmed
    login_with(:write_estimates)
    save_template
    save_template('front  BRAKES')
    assert_response :conflict
    assert JSON.parse(response.body)['exists']

    save_template('Front brakes', overwrite: '1')
    assert_response :success
    assert_equal 1, QboEstimateTemplate.count
  end

  def test_delete
    login_with(:write_estimates)
    save_template
    template = QboEstimateTemplate.last
    delete "/qbo_estimate_templates/#{template.id}"
    assert_redirected_to '/qbo_estimate_templates'
    assert_not QboEstimateTemplate.exists?(template.id)
  end

  def test_edit_and_rename
    login_with(:write_estimates)
    save_template
    template = QboEstimateTemplate.last

    get '/qbo_estimate_templates'
    assert_select "a[href='/qbo_estimate_templates/#{template.id}/edit']"

    get "/qbo_estimate_templates/#{template.id}/edit"
    assert_response :success
    assert_select 'input#qbo_template_name[value="Front brakes"]'
    assert_select '#qbo-save-template-changes'
    # The template's editor has no customer, Save, Save draft or Save as template
    assert_select '#qbo_estimate_customer_name', 0
    assert_select '#qbo-save-draft, #qbo-save-template, input[name=save_and_send]', 0
    assert_select "form#qbo-estimate-form[action='/qbo_estimate_templates/#{template.id}']"

    patch "/qbo_estimate_templates/#{template.id}", params: {
      template_name: 'Front brake job',
      estimate: { customer_memo: 'New memo', lines: { '1' => { item_id: '9701', item_name: 'Labor', description: 'Brakes',
                                                              quantity: '3', rate: '120', taxable: '0' } } }
    }
    assert_redirected_to '/qbo_estimate_templates'
    template.reload
    assert_equal ['Front brake job', 'New memo', 1], [template.name, template.customer_memo, template.lines.size]
    assert_equal '3', template.lines.first.quantity
  end

  def test_renaming_to_a_taken_name_shows_the_editor_again
    login_with(:write_estimates)
    save_template
    save_template('Diagnostic')
    template = QboEstimateTemplate.find_by!(name: 'Diagnostic')
    patch "/qbo_estimate_templates/#{template.id}", params: {
      template_name: 'Front brakes', estimate: { lines: { '1' => { description: 'Kept as typed' } } }
    }
    assert_response :unprocessable_entity
    assert_select 'textarea', text: 'Kept as typed'
    assert_select 'h2', text: /Diagnostic/
    assert_equal 'Diagnostic', template.reload.name
  end

  def test_editor_offers_templates
    login_with(:write_estimates)
    save_template
    get '/qbo_estimates/new', params: { customer_id: 9101 }
    assert_select '#qbo-insert-template option', text: 'Front brakes'
    assert_select '#qbo-save-template'
  end
end

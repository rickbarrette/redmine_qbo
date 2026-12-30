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

class EstimateFollowUpsTest < Redmine::IntegrationTest
  include QboEditorTestHelper

  FollowUps = RedmineQboBilling::EstimateFollowUps
  ON = { 'follow_up_estimates' => '1' }.freeze

  def setup
    Estimate.delete_all
    @user = User.find(2)
    @today = @user.today
  end

  def teardown
    Estimate.delete_all
  end

  def estimate(id, age, status: 'Pending', sales_person: nil)
    record = Estimate.new(id: id, doc_number: "E#{id}", txn_date: @today - age, total_amount: 100, txn_status: status,
                          customer: @customer, sales_person: sales_person)
    record.skip_qbo_push = true
    record.save!
    record
  end

  def ids(scope)
    scope.map(&:id)
  end

  def test_off_by_default
    record = estimate(1, 28)
    with_settings(plugin_redmine_qbo: {}) do
      assert_empty FollowUps.estimates(today: @today)
      assert_not FollowUps.flagged?(record, today: @today)
    end
  end

  def test_ages_oldest_first
    { 1 => 24, 2 => 25, 3 => 60, 4 => 61 }.each { |id, age| estimate(id, age) }
    with_settings(plugin_redmine_qbo: ON) do
      assert_equal [3, 2], ids(FollowUps.estimates(today: @today))
      assert_equal [2, 3], ids(Estimate.order(:id).select { |e| FollowUps.flagged?(e, today: @today) })
    end
    with_settings(plugin_redmine_qbo: ON.merge('follow_up_from_days' => '20', 'follow_up_until_days' => '24')) do
      assert_equal [1], ids(FollowUps.estimates(today: @today))
    end
  end

  def test_only_pending_estimates
    ['Pending', '', nil, 'Accepted', 'Rejected', 'Converted', 'Closed'].each.with_index(1) { |s, id| estimate(id, 28, status: s) }
    with_settings(plugin_redmine_qbo: ON) do
      assert_equal [1, 2, 3], ids(FollowUps.estimates(today: @today))
      assert_equal [1, 2, 3], ids(Estimate.order(:id).select { |e| FollowUps.flagged?(e, today: @today) })
    end
  end

  def test_skipped_estimates
    estimate(1, 28)
    skipped = estimate(2, 28)
    FollowUps.skip('2')
    FollowUps.skip('424242') # not synced: nothing to flag
    with_settings(plugin_redmine_qbo: ON) do
      assert_equal [1], ids(FollowUps.estimates(today: @today))
      assert_not FollowUps.flagged?(skipped.reload, today: @today)
    end
  end

  def test_a_sync_keeps_an_estimate_skipped
    estimate(2, 28)
    FollowUps.skip(2)
    RedmineQboBilling::Company.stubs(:settings).returns(nil)
    remote = Quickbooks::Model::Estimate.new(id: 2, doc_number: 'E2', txn_date: @today - 28, total: 250, txn_status: 'Pending')
    EstimateSyncService.new.send(:persist, remote)
    assert_equal 250, Estimate.find(2)[:total_amount].to_i
    assert_not Estimate.find(2).follow_up?
  end

  def test_master_list
    estimate(1, 28, sales_person: @user.name)
    estimate(2, 28, sales_person: 'Someone Else')
    login_with(:write_estimates, :view_customers)
    get '/qbo_drafts'
    assert_select 'table.qbo-follow-ups', 0
    with_settings(plugin_redmine_qbo: ON) do
      get '/qbo_drafts'
      assert_response :success
      assert_select 'table.qbo-follow-ups tbody tr', 2
      assert_select 'table.qbo-follow-ups a[href=?]', '/qbo_estimates/2/edit'
      assert_select 'table.qbo-follow-ups a[data-method=patch][href*=?]', '/qbo_estimates/2/update_status', 2
      get '/customers'
      assert_select 'a[href=?]', '/qbo_drafts#follow-ups', text: /\(2\)/
      get "/customers/#{@customer.id}"
      assert_select '.qbo-estimate-status-follow-up', 2
    end
  end

  def test_switching_follow_ups_off_and_on
    estimate(1, 28)
    login_with(:write_estimates)
    with_settings(plugin_redmine_qbo: ON) do
      get '/qbo_drafts'
      assert_select 'table.qbo-follow-ups a[data-method=patch][href*=?]', '/qbo_estimates/1/update_follow_up?', 1
      patch '/qbo_estimates/1/update_follow_up', params: { follow_up: '0', back_url: '/qbo_drafts' }
      assert_redirected_to '/qbo_drafts'
      assert_equal ERB::Util.h(I18n.t(:notice_estimate_follow_up_off, number: 'E1')), flash[:notice]
      assert_not Estimate.find(1).follow_up?
      get '/qbo_drafts'
      assert_select 'table.qbo-follow-ups', 0

      2.times { patch '/qbo_estimates/1/update_follow_up', params: { follow_up: '1' } }
      assert_redirected_to '/qbo_estimates/1/edit'
      assert_equal [1], ids(FollowUps.estimates(today: @today))
      patch '/qbo_estimates/424242/update_follow_up', params: { follow_up: '0' }
      assert_response :not_found
    end
  end

  def test_the_switch_is_only_for_pending_estimates_while_follow_ups_are_on
    pending = estimate(1, 2)
    accepted = estimate(2, 28, status: 'Accepted')
    login_with(:write_estimates)
    assert_not FollowUps.switchable?(pending, @user)
    with_settings(plugin_redmine_qbo: ON) do
      assert FollowUps.switchable?(pending, @user.reload)
      assert_not FollowUps.switchable?(accepted, @user)
      assert_not FollowUps.switchable?(nil, @user)
    end
  end

  def test_switching_needs_write_estimates
    estimate(1, 28)
    login_with(:view_customers)
    patch '/qbo_estimates/1/update_follow_up', params: { follow_up: '0' }
    assert_response :forbidden
    assert Estimate.find(1).follow_up?
  end

  def test_invoice_writers_only_get_drafts
    estimate(1, 28)
    login_with(:write_invoices)
    with_settings(plugin_redmine_qbo: ON) do
      get '/qbo_drafts'
      assert_response :success
      assert_select '#follow-ups', 0
    end
  end

  def test_my_page_block_lists_the_users_own
    estimate(1, 28, sales_person: @user.name)
    estimate(2, 28, sales_person: 'Someone Else')
    @user.pref.my_page_layout = { 'top' => ['qbo_follow_ups'] }
    @user.pref.save!
    login_with(:write_estimates)
    get '/my/page'
    assert_response :success
    assert_select '#block-qbo_follow_ups .nodata', text: I18n.t(:text_qbo_follow_ups_off)
    with_settings(plugin_redmine_qbo: ON) do
      get '/my/page'
      assert_select '#block-qbo_follow_ups table.qbo-follow-ups tbody tr', 1
      assert_select '#block-qbo_follow_ups a[href=?]', '/qbo_estimates/1/edit'
    end
  end
end

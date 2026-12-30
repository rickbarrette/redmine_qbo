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

# Connecting to QuickBooks, manual syncs and billing, and Intuit's webhook
class QboControllerTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :members, :member_roles, :roles, :issues, :trackers,
           :projects_trackers, :issue_statuses, :enabled_modules, :enumerations, :workflows

  SECRET = 'webhook-secret'.freeze

  def setup
    Qbo.delete_all
    Customer.where(id: 9101).delete_all
  end

  # Redmine keeps plugin settings with indifferent access (RedmineQbo.settings reads symbol keys)
  def settings(token)
    { 'webhook_token' => token }.with_indifferent_access
  end

  def signed(body, secret = SECRET)
    Base64.strict_encode64(OpenSSL::HMAC.digest(OpenSSL::Digest.new('sha256'), secret, body))
  end

  def post_webhook(body, signature)
    post '/qbo/webhook', params: body, headers: { 'CONTENT_TYPE' => 'application/json', 'intuit-signature' => signature }
  end

  # ---- webhook ----

  def test_webhook_with_a_valid_signature_queues_the_job
    body = '{"eventNotifications":[]}'
    WebhookProcessJob.expects(:perform_later).with(body)
    with_settings plugin_redmine_qbo: settings(SECRET) do
      post_webhook(body, signed(body))
    end
    assert_response :ok
  end

  def test_webhook_refuses_bad_or_missing_signatures
    body = '{"eventNotifications":[]}'
    WebhookProcessJob.expects(:perform_later).never
    with_settings plugin_redmine_qbo: settings(SECRET) do
      post_webhook(body, signed(body, 'wrong'))
      assert_response :unauthorized
      post_webhook(body, '')
      assert_response :unauthorized
    end
    with_settings plugin_redmine_qbo: settings('') do
      post_webhook(body, signed(body, ''))
      assert_response :unauthorized
    end
  end

  def test_webhook_needs_no_login
    body = '{}'
    WebhookProcessJob.stubs(:perform_later)
    with_settings login_required: '1', plugin_redmine_qbo: settings(SECRET) do
      post_webhook(body, signed(body))
    end
    assert_response :ok
  end

  # ---- admin pages ----

  def test_connecting_and_syncing_are_admin_only
    log_user('jsmith', 'jsmith')
    get '/qbo/authenticate'
    assert_response :forbidden
    post '/qbo/sync'
    assert_response :forbidden
    post '/qbo/sync/Item'
    assert_response :forbidden
    get '/qbo/oauth_callback', params: { code: 'x', state: 'y', realmId: '1' }
    assert_response :forbidden
  end

  def test_authenticate_redirects_to_intuit_with_a_state
    log_user('admin', 'admin')
    QboOauthService.expects(:authorization_url).with { |args| args[:state].present? && args[:callback_url].end_with?('/qbo/oauth_callback') }
                   .returns('https://appcenter.intuit.com/connect/oauth2?x=1')
    get '/qbo/authenticate'
    assert_redirected_to 'https://appcenter.intuit.com/connect/oauth2?x=1'
  end

  def test_oauth_callback_checks_the_state
    log_user('admin', 'admin')
    QboOauthService.expects(:exchange!).never
    get '/qbo/oauth_callback', params: { code: 'abc', state: 'forged', realmId: '123' }
    assert_redirected_to '/settings/plugin/redmine_qbo'
    assert_equal I18n.t(:notice_qbo_oauth_state_mismatch), flash[:error]
  end

  def test_oauth_callback_connects
    QboSyncDispatcher.expects(:sync!).with(full_sync: false)
    log_user('admin', 'admin')
    state = nil
    QboOauthService.stubs(:authorization_url).with { |args| state = args[:state] }.returns('https://intuit.example/')
    get '/qbo/authenticate'
    QboOauthService.expects(:exchange!).with(code: 'abc', callback_url: anything, realm_id: '123')
    get '/qbo/oauth_callback', params: { code: 'abc', state: state, realmId: '123' }
    assert_redirected_to '/settings/plugin/redmine_qbo'
    assert_equal I18n.t(:label_connected), flash[:notice]

    # The state is used once
    get '/qbo/oauth_callback', params: { code: 'abc', state: state, realmId: '123' }
    assert_equal I18n.t(:notice_qbo_oauth_state_mismatch), flash[:error]
  end

  def test_oauth_failure_is_reported
    log_user('admin', 'admin')
    state = nil
    QboOauthService.stubs(:authorization_url).with { |args| state = args[:state] }.returns('https://intuit.example/')
    get '/qbo/authenticate'
    QboOauthService.stubs(:exchange!).raises(OAuth2::Error.new(Struct.new(:parsed, :body, :status).new({}, 'bad', 400)))
    get '/qbo/oauth_callback', params: { code: 'abc', state: state, realmId: '123' }
    assert_redirected_to '/settings/plugin/redmine_qbo'
    assert_equal I18n.t(:label_error), flash[:error]
  end

  def test_sync
    log_user('admin', 'admin')
    QboSyncDispatcher.expects(:sync!).with(full_sync: true)
    post '/qbo/sync', params: { full_sync: 'true' }
    assert_response :redirect
    assert_equal I18n.t(:label_syncing), flash[:notice]
  end

  # A row's Sync button on the settings page, for types without a sync action of their own
  def test_sync_entity
    log_user('admin', 'admin')
    Item.expects(:sync)
    post '/qbo/sync/Item'
    assert_response :redirect
    assert_equal I18n.t(:label_syncing), flash[:notice]
  end

  def test_sync_entity_only_syncs_synced_types
    log_user('admin', 'admin')
    post '/qbo/sync/User'
    assert_response :not_found
  end

  # ---- billing ----

  def billable_issue
    customer = Customer.new(id: 9101, name: 'Jane Customer')
    customer.skip_qbo_push = true
    customer.save!
    User.find(3).update_column(:employee_id, 31)
    Issue.find(1).tap { |i| i.update_columns(customer_id: 9101, assigned_to_id: 3) }
  end

  def test_bill_needs_the_permission
    billable_issue
    log_user('jsmith', 'jsmith')
    Role.find(1).remove_permission!(:bill_issues)
    post '/bill/1'
    assert_response :forbidden
    post '/bill/99999'
    assert_response :not_found
  end

  def test_bill_queues_the_job
    issue = billable_issue
    Qbo.new(realm_id: '1').save!(validate: false)
    Role.find(1).add_permission!(:bill_issues)
    log_user('jsmith', 'jsmith')
    BillIssueTimeJob.expects(:perform_later).with(issue.id)
    post "/bill/#{issue.id}"
    assert_redirected_to "/issues/#{issue.id}"
    assert_match 'Jane Customer', flash[:notice]
  end

  # Without an employee the time can't be billed, but what other plugins have on the issue can
  def test_bill_lets_other_plugins_bill_without_an_employee
    issue = billable_issue
    User.find(3).update_column(:employee_id, nil)
    Qbo.new(realm_id: '1').save!(validate: false)
    Role.find(1).add_permission!(:bill_issues)
    log_user('jsmith', 'jsmith')
    Redmine::Hook.stubs(:call_hook).returns('')
    Redmine::Hook.stubs(:call_hook).with(:qbo_bill_issue, { issue: issue }).returns([true])
    BillIssueTimeJob.expects(:perform_later).never

    issue.time_entries.update_all(billed: true)
    post '/bill/1'
    assert_match 'Jane Customer', flash[:notice]
    assert_nil flash[:warning]

    issue.time_entries.update_all(billed: false)
    assert issue.time_entries.exists?
    post '/bill/1'
    assert_equal I18n.t(:notice_billing_time_left_no_employee), flash[:warning]
  end

  def test_bill_explains_what_is_missing
    Role.find(1).add_permission!(:bill_issues)
    log_user('jsmith', 'jsmith')
    BillIssueTimeJob.expects(:perform_later).never
    Issue.find(1).update_columns(customer_id: nil)
    post '/bill/1'
    assert_equal I18n.t(:notice_billing_error_no_customer), flash[:error]

    billable_issue
    post '/bill/1'
    assert_equal I18n.t(:notice_billing_error_no_qbo), flash[:error]

    User.find(3).update_column(:employee_id, nil)
    post '/bill/1'
    assert_equal I18n.t(:notice_billing_error_no_employee), flash[:error]
  end

  # ---- settings from environment variables (hosted shops sharing one Intuit app) ----

  # Sets environment variables for the block, then puts back what was there (nil = unset)
  def with_env(vars)
    saved = vars.keys.to_h { |k| [k, ENV[k]] }
    vars.each { |k, v| ENV[k] = v }
    yield
  ensure
    saved.each { |k, v| ENV[k] = v }
  end

  def test_shared_return_address_is_used_and_the_state_names_the_host
    QboSyncDispatcher.expects(:sync!).with(full_sync: false)
    log_user('admin', 'admin')
    router = 'https://qbo.example.com/callback'
    state = nil
    with_env('QBO_OAUTH_CALLBACK_URL' => router) do
      with_settings host_name: 'acme.example.com' do
        QboOauthService.expects(:authorization_url).with { |args| state = args[:state]; args[:callback_url] == router }
                       .returns('https://intuit.example/')
        get '/qbo/authenticate'
        assert state.end_with?('~acme.example.com'), "state #{state.inspect} should end with the host"

        # The token exchange sends the same return address
        QboOauthService.expects(:exchange!).with(code: 'abc', callback_url: router, realm_id: '123')
        get '/qbo/oauth_callback', params: { code: 'abc', state: state, realmId: '123' }
        assert_redirected_to '/settings/plugin/redmine_qbo'
      end
    end
  end

  def test_without_a_shared_return_address_nothing_changes
    log_user('admin', 'admin')
    with_env('QBO_OAUTH_CALLBACK_URL' => nil) do
      QboOauthService.expects(:authorization_url)
                     .with { |args| !args[:state].include?('~') && args[:callback_url].end_with?('/qbo/oauth_callback') }
                     .returns('https://intuit.example/')
      get '/qbo/authenticate'
    end
  end

  # A self-hosted Redmine (no router, its own app): the whole connect, with only Intuit stubbed.
  # QuickBooks' CompanyInfo answer has Id 1, never the realm id.
  def test_connecting_without_the_router_saves_the_company
    QboSyncDispatcher.expects(:sync!).with(full_sync: false)
    log_user('admin', 'admin')
    token = OAuth2::AccessToken.new(OAuth2::Client.new('id', 'secret', site: 'https://oauth.example'),
                                    'new-access', refresh_token: 'new-refresh')
    QboOauthService.stubs(:client).returns(stub(auth_code: stub(get_token: token)))
    Quickbooks::Service::CompanyInfo.any_instance.stubs(:fetch_by_id).with('123')
                                    .returns(Quickbooks::Model::CompanyInfo.new(id: '1'))
    Qbo.any_instance.stubs(:refresh_token!)
    QboRouterClient.expects(:link!).never
    state = nil
    with_env('QBO_OAUTH_CALLBACK_URL' => nil, 'QBO_ROUTER_URL' => nil) do
      QboOauthService.stubs(:authorization_url).with { |args| state = args[:state] }.returns('https://intuit.example/')
      get '/qbo/authenticate'
      get '/qbo/oauth_callback', params: { code: 'abc', state: state, realmId: '123' }
    end
    assert_redirected_to '/settings/plugin/redmine_qbo'
    assert_equal I18n.t(:label_connected), flash[:notice]
    assert_equal '123', Qbo.first&.realm_id.to_s
  end

  def test_a_company_linked_to_another_shop_is_explained
    log_user('admin', 'admin')
    state = nil
    QboOauthService.stubs(:authorization_url).with { |args| state = args[:state] }.returns('https://intuit.example/')
    get '/qbo/authenticate'
    QboOauthService.stubs(:exchange!).raises(QboRouterClient::Refused, 'taken')
    get '/qbo/oauth_callback', params: { code: 'abc', state: state, realmId: '123' }
    assert_redirected_to '/settings/plugin/redmine_qbo'
    assert_equal I18n.t(:notice_qbo_company_linked_elsewhere), flash[:error]
  end

  def test_environment_settings_win_over_plugin_settings
    with_env('QBO_CLIENT_ID' => 'env-id', 'QBO_CLIENT_SECRET' => ' env-secret ', 'QBO_WEBHOOK_TOKEN' => nil) do
      with_settings plugin_redmine_qbo: { 'oauth_consumer_key' => 'setting-id', 'oauth_consumer_secret' => 'setting-secret',
                                          'webhook_token' => 'setting-token' }.with_indifferent_access do
        assert_equal 'env-id', RedmineQbo.oauth_consumer_key
        assert_equal 'env-secret', RedmineQbo.oauth_consumer_secret
        assert_equal 'setting-token', RedmineQbo.webhook_token_secret, 'an unset variable falls back to the setting'
      end
    end
    with_env('QBO_CLIENT_ID' => '  ') do
      with_settings plugin_redmine_qbo: { 'oauth_consumer_key' => 'setting-id' }.with_indifferent_access do
        assert_equal 'setting-id', RedmineQbo.oauth_consumer_key, 'a blank variable counts as unset'
      end
    end
  end

  def test_webhook_checks_the_environment_token
    body = '{"eventNotifications":[]}'
    WebhookProcessJob.expects(:perform_later).with(body).once
    with_env('QBO_WEBHOOK_TOKEN' => 'env-token') do
      with_settings plugin_redmine_qbo: settings(SECRET) do
        post_webhook(body, signed(body, SECRET))
        assert_response :unauthorized
        post_webhook(body, signed(body, 'env-token'))
        assert_response :ok
      end
    end
  end

  def test_settings_page_locks_fields_set_on_the_server
    log_user('admin', 'admin')
    with_env('QBO_CLIENT_ID' => 'env-id', 'QBO_CLIENT_SECRET' => 'env-secret',
             'QBO_OAUTH_CALLBACK_URL' => 'https://qbo.example.com/callback') do
      with_settings plugin_redmine_qbo: { 'oauth_consumer_key' => 'stored-id', 'webhook_token' => 'stored-token' }.with_indifferent_access do
        get '/settings/plugin/redmine_qbo'
      end
    end
    assert_response :success
    assert_select 'input[type=text][name=?]', 'settings[oauth_consumer_key]', 0
    assert_select 'input[type=hidden][name=?][value=?]', 'settings[oauth_consumer_key]', 'stored-id'
    assert_select 'input[type=password][name=?]', 'settings[oauth_consumer_secret]', 0
    assert_select 'span', text: I18n.t(:text_qbo_set_on_server, name: 'QBO_CLIENT_ID')
    assert_select 'input[type=text][name=?][value=?]', 'settings[webhook_token]', 'stored-token'
    assert_select 'code', text: 'https://qbo.example.com/callback'
    assert_not_includes response.body, 'env-secret'
  end

  def test_webhook_error_is_not_reported_as_a_bad_signature
    WebhookProcessJob.stubs(:perform_later).raises('queue down')
    with_settings plugin_redmine_qbo: settings(SECRET) do
      post_webhook('{}', signed('{}'))
    end
    assert_response :internal_server_error
  end

  def test_a_link_cannot_start_a_sync
    log_user('admin', 'admin')
    QboSyncDispatcher.expects(:sync!).never
    get '/qbo/sync'
    assert_response :not_found
  end
end

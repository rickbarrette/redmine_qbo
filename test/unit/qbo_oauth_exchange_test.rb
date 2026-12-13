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

# Connecting: the company check after the token exchange, and the QuickBooks router's confirmation
class QboOauthExchangeTest < ActiveSupport::TestCase
  ROUTER_ENV = { 'QBO_OAUTH_CALLBACK_URL' => 'https://qbo.example.com/callback',
                 'QBO_ROUTER_URL' => nil, 'QBO_ROUTER_SECRET' => 'router-secret' }.freeze

  def setup
    # A real access token: the QuickBooks service builds its connection from it (no request is made)
    @token = OAuth2::AccessToken.new(OAuth2::Client.new('id', 'secret', site: 'https://oauth.example'),
                                     'new-access', refresh_token: 'new-refresh')
    QboOauthService.stubs(:client).returns(stub(auth_code: stub(get_token: @token)))
  end

  # Sets environment variables for the block, then puts back what was there (nil = unset)
  def with_env(vars)
    saved = vars.keys.to_h { |k| [k, ENV[k]] }
    vars.each { |k, v| ENV[k] = v }
    yield
  ensure
    saved.each { |k, v| ENV[k] = v }
  end

  def company(id)
    Quickbooks::Service::CompanyInfo.any_instance.stubs(:fetch_by_id).with(id.to_s)
                                    .returns(Quickbooks::Model::CompanyInfo.new(id: id.to_s))
  end

  def exchange(realm = '123')
    QboOauthService.exchange!(code: 'abc', callback_url: 'https://acme.example.com/qbo/oauth_callback', realm_id: realm)
  end

  # ---- the company check ----

  def test_a_confirmed_company_is_saved
    company('123')
    QboRouterClient.expects(:link!).never
    QboConnectionService.expects(:replace!).with(token: 'new-access', refresh_token: 'new-refresh', realm_id: '123')
    with_env('QBO_OAUTH_CALLBACK_URL' => nil) { exchange }
  end

  def test_tokens_for_another_company_are_refused
    Quickbooks::Service::CompanyInfo.any_instance.stubs(:fetch_by_id)
                                    .raises(Quickbooks::AuthorizationFailure.new(code: '401'))
    QboConnectionService.expects(:replace!).never
    with_env('QBO_OAUTH_CALLBACK_URL' => nil) do
      assert_raises(Quickbooks::AuthorizationFailure) { exchange }
    end
  end

  def test_a_different_company_in_the_answer_is_refused
    Quickbooks::Service::CompanyInfo.any_instance.stubs(:fetch_by_id)
                                    .returns(Quickbooks::Model::CompanyInfo.new(id: '999'))
    QboConnectionService.expects(:replace!).never
    with_env('QBO_OAUTH_CALLBACK_URL' => nil) do
      assert_raises(RuntimeError) { exchange }
    end
  end

  def test_a_bad_company_id_is_refused_before_asking_quickbooks
    Quickbooks::Service::CompanyInfo.any_instance.expects(:fetch_by_id).never
    QboConnectionService.expects(:replace!).never
    ['', '12ab', '1/../2', nil].each do |realm|
      assert_raises(ArgumentError) { exchange(realm) }
    end
  end

  # ---- the router (hosted shops) ----

  def test_behind_the_router_the_company_is_linked_before_saving
    company('123')
    calls = sequence('connect')
    with_settings host_name: 'acme.example.com' do
      QboRouterClient.expects(:link!).with(realm_id: '123', host: 'acme.example.com').in_sequence(calls)
      QboConnectionService.expects(:replace!).in_sequence(calls)
      with_env(ROUTER_ENV) { exchange }
    end
  end

  def test_a_refused_link_saves_nothing
    company('123')
    QboRouterClient.stubs(:link!).raises(QboRouterClient::Refused, 'taken')
    QboConnectionService.expects(:replace!).never
    with_env(ROUTER_ENV) do
      assert_raises(QboRouterClient::Refused) { exchange }
    end
  end

  def test_link_posts_a_signed_request
    sent = nil
    QboRouterClient.expects(:deliver).with { |uri, body, signature| sent = [uri, body, signature] }
                   .returns(Net::HTTPOK.new('1.1', '200', 'OK'))
    with_env(ROUTER_ENV.merge('QBO_ROUTER_URL' => 'http://qbo-router:8080/')) do
      QboRouterClient.link!(realm_id: 123, host: 'acme.example.com')
    end
    uri, body, signature = sent
    assert_equal 'http://qbo-router:8080/link', uri.to_s
    data = JSON.parse(body)
    assert_equal %w[123 acme.example.com], data.values_at('realm_id', 'host')
    assert_in_delta Time.now.to_i, data['ts'], 5
    assert_equal Base64.strict_encode64(OpenSSL::HMAC.digest('sha256', 'router-secret', body)), signature
  end

  def test_link_reports_what_the_router_said
    with_env(ROUTER_ENV) do
      QboRouterClient.stubs(:deliver).returns(Net::HTTPConflict.new('1.1', '409', 'Conflict'))
      assert_raises(QboRouterClient::Refused) { QboRouterClient.link!(realm_id: '1', host: 'acme.example.com') }
      QboRouterClient.stubs(:deliver).returns(Net::HTTPBadGateway.new('1.1', '502', 'Bad Gateway'))
      error = assert_raises(RuntimeError) { QboRouterClient.link!(realm_id: '1', host: 'acme.example.com') }
      assert_match '502', error.message
    end
  end

  def test_link_needs_the_secret
    QboRouterClient.expects(:deliver).never
    with_env(ROUTER_ENV.merge('QBO_ROUTER_SECRET' => ' ')) do
      error = assert_raises(RuntimeError) { QboRouterClient.link!(realm_id: '1', host: 'acme.example.com') }
      assert_match 'QBO_ROUTER_SECRET', error.message
    end
  end

  def test_router_url
    with_env('QBO_OAUTH_CALLBACK_URL' => 'https://qbo.example.com/callback', 'QBO_ROUTER_URL' => nil) do
      assert_equal 'https://qbo.example.com', RedmineQbo.router_url
    end
    with_env('QBO_OAUTH_CALLBACK_URL' => 'http://localhost:8080/callback', 'QBO_ROUTER_URL' => nil) do
      assert_equal 'http://localhost:8080', RedmineQbo.router_url
    end
    with_env('QBO_OAUTH_CALLBACK_URL' => 'https://qbo.example.com/callback', 'QBO_ROUTER_URL' => 'http://qbo-router:8080') do
      assert_equal 'http://qbo-router:8080', RedmineQbo.router_url
    end
    with_env('QBO_OAUTH_CALLBACK_URL' => nil, 'QBO_ROUTER_URL' => nil) do
      assert_nil RedmineQbo.router_url
      assert_not QboRouterClient.enabled?
    end
  end
end

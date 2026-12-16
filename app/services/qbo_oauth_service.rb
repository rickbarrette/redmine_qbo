#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

class QboOauthService

  # Generates the QuickBooks OAuth authorization URL with the specified callback URL.
  # The URL includes necessary parameters such as response type, state, and scope.
  # The state value must be stored by the caller and checked when the callback arrives.
  def self.authorization_url(callback_url:, state:)
    client.auth_code.authorize_url(
      redirect_uri: callback_url,
      response_type: "code",
      state: state,
      scope: "com.intuit.quickbooks.accounting"
    )
  end

  # Exchanges the authorization code for access and refresh tokens, checks they are for the company in the
  # callback, tells the QuickBooks router (hosted shops) that company is ours, and only then creates or replaces
  # the QBO connection record. Any failure leaves the existing connection as it was.
  def self.exchange!(code:, callback_url:, realm_id:)
    resp = client.auth_code.get_token(code, redirect_uri: callback_url)
    verify_company!(resp, realm_id)
    QboRouterClient.link!(realm_id: realm_id, host: Setting.host_name) if QboRouterClient.enabled?
    QboConnectionService.replace!( token: resp.token, refresh_token: resp.refresh_token, realm_id: realm_id )
  end

  # The callback's realmId is only a URL parameter. Reading that company's CompanyInfo with the new tokens
  # proves they belong to it: the request is made under that company, and QuickBooks refuses (401/403)
  # tokens for any other. The answer's own Id doesn't help: QuickBooks numbers the CompanyInfo record 1
  # in every company, so it is never the realm id.
  def self.verify_company!(access_token, realm_id)
    raise ArgumentError, "QuickBooks sent no valid company id (#{realm_id.inspect})" unless realm_id.to_s.match?(/\A\d+\z/)

    info = Quickbooks::Service::CompanyInfo.new(company_id: realm_id.to_s, access_token: access_token)
                                           .fetch_by_id(realm_id.to_s)
    raise "QuickBooks didn't confirm company #{realm_id}" unless info.is_a?(Quickbooks::Model::CompanyInfo)
  end

  # Constructs and returns an OAuth2 client instance configured with the application's credentials and settings.
  def self.client
    Qbo.construct_oauth2_client
  end
end
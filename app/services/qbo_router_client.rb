#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

require 'net/http'

# Tells the QuickBooks router (hosted shops, see README "Settings from environment variables") which
# company this Redmine connected, so the router sends it that company's webhooks. Called after the
# token exchange proved the company is ours. The request is signed with QBO_ROUTER_SECRET, which only
# the servers have: a shop admin can't link a company to another shop.
class QboRouterClient
  # The router refused: the company is already linked to another shop
  class Refused < StandardError; end

  SIGNATURE_HEADER = 'X-Qbo-Router-Signature'.freeze

  # Only behind a shared return address (QBO_OAUTH_CALLBACK_URL)
  def self.enabled?
    RedmineQbo.oauth_callback_url.present?
  end

  def self.link!(realm_id:, host:)
    secret = RedmineQbo.router_secret or raise 'QBO_ROUTER_SECRET is not set'
    base = RedmineQbo.router_url or raise 'No QuickBooks router address (QBO_ROUTER_URL)'

    body = { realm_id: realm_id.to_s, host: host.to_s, ts: Time.now.to_i }.to_json
    response = deliver(URI.parse("#{base}/link"), body, sign(secret, body))
    case response
    when Net::HTTPSuccess then true
    when Net::HTTPConflict then raise Refused, "company #{realm_id} is linked to another shop"
    else raise "QuickBooks router answered HTTP #{response.code}"
    end
  end

  def self.sign(secret, body)
    Base64.strict_encode64(OpenSSL::HMAC.digest('sha256', secret, body))
  end

  def self.deliver(uri, body, signature)
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https', open_timeout: 5, read_timeout: 10) do |http|
      http.post(uri.request_uri, body, 'Content-Type' => 'application/json', SIGNATURE_HEADER => signature)
    end
  end
end

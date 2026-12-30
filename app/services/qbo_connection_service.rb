#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

class QboConnectionService

  # Returns the current QBO connection record. Raises an error if no connection exists.
  def self.current!
    Qbo.first || raise("QBO not connected")
  end

  # Replaces the existing QBO connection with new credentials. Deletes all existing records and creates a new one with the provided token, refresh token, and realm ID. Refreshes the token immediately after creation.
  def self.replace!(token:, refresh_token:, realm_id:)
    Qbo.transaction do
      Qbo.destroy_all
      qbo = Qbo.create!(
        oauth2_access_token: token,
        oauth2_refresh_token: refresh_token,
        realm_id: realm_id
      )
      qbo.refresh_token!
      qbo
    end.tap do
      # It may be another company
      RedmineQboBilling::Company.forget!
      RedmineQboBilling::SalesTax.forget!
    end
  end

  # Performs authenticaed requests with QBO service
  def self.with_qbo_service(entity: nil)
    qbo = current!
    raise "An entity to sync is required" unless entity
    service_class ||= "Quickbooks::Service::#{entity}".constantize
    qbo.perform_authenticated_request do |access_token|
      service = service_class.new( company_id: qbo.realm_id, access_token: access_token )
      yield service
    end
  end
end
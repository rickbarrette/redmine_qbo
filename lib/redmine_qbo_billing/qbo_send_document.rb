#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

module RedmineQboBilling
  # QuickBooks' "send" call: QuickBooks emails a document with its own email template, from the company's
  # email settings, and marks it sent. Works for invoices, estimates and refund receipts.
  module QboSendDocument
    # Emails the document to the customer (to email_address, or the document's billing email when blank).
    # Returns the sent document, or nil.
    def send_document(id, email_address = nil)
      query = email_address.present? ? "?sendTo=#{CGI.escape(email_address.to_s.strip)}" : ""
      url = "#{url_for_resource(model::REST_RESOURCE)}/#{id}/send#{query}"
      response = do_http_post(url, "", {}, { 'Content-Type' => 'application/octet-stream' })
      return nil unless response.code.to_i == 200

      model.from_xml(parse_singular_entity_response(model, response.plain_body))
    end
  end
end

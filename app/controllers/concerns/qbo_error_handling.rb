#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# QuickBooks errors the billing pages (estimates, invoices, payments, refunds) show to the user instead of failing.
# A timeout or a busy QuickBooks gets a message of its own: QuickBooks ends a request after 45 seconds, and a save
# can go through even when the answer never arrives, so the user should look in QuickBooks before trying again.
module QboErrorHandling
  extend ActiveSupport::Concern

  # QuickBooks timed out (the gem raises ServiceUnavailable for 502, 503 and 504) or is limiting our calls
  BUSY_ERRORS = [Quickbooks::ServiceUnavailable, Quickbooks::TooManyRequests, Quickbooks::ThrottleExceeded].freeze

  QBO_ERRORS = [RedmineQboBilling::EstimateWriter::Error, Quickbooks::IntuitRequestException,
                Quickbooks::InvalidModelException, Quickbooks::AuthorizationFailure, *BUSY_ERRORS,
                # redmine_qbo raises plain errors when QuickBooks isn't connected or the token can't be refreshed
                RuntimeError].freeze

  def self.busy?(error)
    BUSY_ERRORS.any? { |klass| error.is_a?(klass) } || RedmineQbo::RequestId.in_progress?(error)
  end

  private

  # QuickBooks errors carry their detail separately from the message
  def qbo_message(error)
    return l(:error_qbo_busy) if QboErrorHandling.busy?(error)

    detail = error.respond_to?(:detail) ? error.detail.to_s : ''
    message = error.message.to_s
    detail.present? && !message.include?(detail) ? "#{message}: #{detail}" : message
  end
end

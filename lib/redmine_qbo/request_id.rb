#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

module RedmineQbo
  # QuickBooks' requestid: a create sent again with the same id is recognised as a repeat instead of making a second
  # record, e.g. when the answer to the first was lost to a timeout. Pass what identifies the record:
  #
  #   RequestId.create(service, payment, RequestId.options('payment', form.token, form.amount))
  module RequestId
    # QuickBooks allows 50 characters
    LENGTH = 40

    module_function

    def for(*parts)
      Digest::SHA256.hexdigest(parts.flatten.map(&:to_s).to_json)[0, LENGTH]
    end

    # While the first request with an id is still being worked on, QuickBooks answers a repeat with 425 (Too Early),
    # which quickbooks-ruby raises as a plain error
    IN_PROGRESS = /HTTP Error Code: 425\b/
    TRIES = 6

    def in_progress?(error)
      error.message.to_s.match?(IN_PROGRESS)
    end

    # Creates the record; sent twice at the same moment, the second waits for the first and returns the same record
    def create(service, record, options)
      tries = 0
      begin
        service.create(record, options)
      rescue StandardError => e
        raise unless in_progress?(e) && (tries += 1) < TRIES

        sleep 1
        retry
      end
    end

    # The options for a quickbooks-ruby service's create
    def options(*parts)
      { query: { requestid: self.for(*parts) } }
    end
  end
end

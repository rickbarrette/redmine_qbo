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
  # A value from QuickBooks kept in the Rails cache. When it's due to be looked up again, pages keep getting the kept
  # one while QboKeptValueJob does that, so nobody waits for it. Only without one is it looked up right away.
  #
  # source: a module with a CACHE_KEY and look_up, which returns [value, how long it's fresh], or nil when QuickBooks
  # couldn't be read (nothing is kept then). A nil value means there's none, and never replaces a kept one.
  module KeptValue
    # How long a value is still shown after its last lookup, e.g. over a weekend
    KEEP = 3.days
    # One refresh at a time; a failed one is tried again after this
    REFRESH_EVERY = 1.minute

    module_function

    def read(source)
      PageMemo.fetch(source::CACHE_KEY) do
        entry = Rails.cache.read(source::CACHE_KEY)
        if entry
          refresh_later(source) if entry[:fresh_until] <= Time.now
          entry[:value]
        else
          look_up(source)
        end
      end
    end

    # Looks the value up in QuickBooks and keeps it
    def look_up(source)
      value, fresh_for = source.look_up
      return nil unless fresh_for
      return nil if value.nil? && Rails.cache.read(source::CACHE_KEY)&.fetch(:value)

      Rails.cache.write(source::CACHE_KEY, { value: value, fresh_until: Time.now + fresh_for }, expires_in: KEEP)
      value
    end

    def forget(source)
      PageMemo.forget(source::CACHE_KEY)
      Rails.cache.delete(source::CACHE_KEY)
    end

    def refresh_later(source)
      claim = "#{source::CACHE_KEY}:refreshing"
      # Read first: the file store's unless_exist also counts an expired entry, which reading removes
      return if Rails.cache.read(claim)
      return unless Rails.cache.write(claim, true, unless_exist: true, expires_in: REFRESH_EVERY)

      QboKeptValueJob.perform_later(source.name)
    rescue StandardError => e
      Rails.logger.warn "[RedmineQboBilling] Could not queue a refresh of #{source.name}: #{e.message}"
    end
  end
end

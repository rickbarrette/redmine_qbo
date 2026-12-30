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
  # One billing of an issue at a time, without holding a database transaction (and the issue's row) while QuickBooks
  # answers, which would keep everyone else from saving the work order. It's a named lock on the database connection:
  # the database drops it if the process dies.
  module BillingLock
    # Another billing of the same issue is still running. The job's retry tries again.
    class Busy < StandardError; end

    # Seconds to wait for it
    WAIT = 30

    # kind: what's billed ('time', 'line items'), each with its own lock
    def self.with(issue, kind, wait: WAIT)
      # The same connection throughout: the lock belongs to it
      ActiveRecord::Base.connection_pool.with_connection do |connection|
        # SQLite only has one writer: lock the row, as before
        next issue.with_lock { yield } unless connection.supports_advisory_locks?

        key = key_for(connection, issue, kind)
        acquire(connection, key, wait) || raise(Busy, "Issue ##{issue.id} is already being billed (#{kind})")
        begin
          yield
        ensure
          connection.release_advisory_lock(key)
        end
      end
    end

    def self.acquire(connection, key, wait)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + wait
      until connection.get_advisory_lock(key)
        return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

        sleep 0.5
      end
      true
    end
    private_class_method :acquire

    # A number (PostgreSQL needs one), with the database's name: MySQL's locks are shared by the whole server
    def self.key_for(connection, issue, kind)
      Digest::SHA256.hexdigest(['redmine_qbo', connection.current_database, kind, issue.id].join('/'))[0, 15].to_i(16)
    end
  end
end

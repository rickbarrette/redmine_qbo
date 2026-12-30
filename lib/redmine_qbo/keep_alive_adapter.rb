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
  # Faraday's Net::HTTP adapter with connections to QuickBooks kept open between requests: opening one takes about
  # a quarter of a second, for each request. Used by quickbooks-ruby (Quickbooks.http_adapter, see QuickbooksOauth).
  #
  # A kept connection may have been closed by QuickBooks meanwhile. Net::HTTP notices when it was before the request;
  # if it's lost during one, a read is tried once more on a new connection. A save never is, since it may have
  # reached QuickBooks, and it only reuses a connection used moments ago.
  class KeepAliveAdapter < Faraday::Adapter::NetHttp
    READ_IDLE = 120
    SAVE_IDLE = 5
    MAX_KEPT = 5
    LOST = [IOError, Errno::ECONNRESET, Errno::ECONNABORTED, Errno::EPIPE, OpenSSL::SSL::SSLError].freeze

    # Open connections nobody is using, by host. A connection is only ever used by one thread: it's taken out for a
    # request and put back when the whole answer was read.
    module Pool
      @lock = Mutex.new
      @kept = {}
      @pid = Process.pid

      module_function

      def take(key, idle)
        http, old = @lock.synchronize do
          after_fork
          list = @kept[key] || []
          expired, list = list.partition { |entry| now - entry.last > READ_IDLE }
          entry = list.pop if list.any? && now - list.last.last <= idle
          @kept[key] = list
          [entry&.first, expired]
        end
        old.each { |entry| close(entry.first) }
        http
      end

      def put(key, http)
        extra = @lock.synchronize do
          after_fork
          list = (@kept[key] ||= [])
          list.push([http, now])
          list.shift if list.size > MAX_KEPT
        end
        close(extra.first) if extra
      end

      def close(http)
        http.finish if http.started?
      rescue IOError, SystemCallError, OpenSSL::SSL::SSLError
        nil
      end

      def clear
        @lock.synchronize { @kept.values.flatten(1).tap { @kept = {} } }.each { |entry| close(entry.first) }
      end

      # The parent process still uses its connections: leave them alone, without closing them
      def after_fork
        return if @pid == Process.pid

        @pid = Process.pid
        @kept = {}
      end

      def now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end

    def build_connection(env)
      kept = Pool.take(pool_key(env), env[:method] == :get ? READ_IDLE : SAVE_IDLE)
      return super unless kept

      configure_request(kept, env[:request])
      kept
    end

    private

    # Worked out once per request: Faraday fills in SSL options while connecting, which would change it
    def pool_key(env)
      env[:keep_alive_key] ||=
        [env[:url].scheme, env[:url].hostname, env[:url].port, env[:request][:proxy]&.uri.to_s, env[:ssl].to_h]
    end

    def request_with_wrapped_block(http, env, &block)
      reused = http.started?
      request_keeping_open(http, env, &block)
    rescue *LOST
      raise unless reused && env[:method] == :get && block.nil?

      request_keeping_open(Faraday::Adapter::NetHttp.instance_method(:build_connection).bind_call(self, env), env)
    end

    def request_keeping_open(http, env, &block)
      complete = false
      http.start unless http.started?
      http.keep_alive_timeout = READ_IDLE
      response = http.request(create_request(env)) do |answer|
        save_http_response(env, answer)
        answer.read_body(&block) if block
      end
      complete = true
      response
    ensure
      complete ? Pool.put(pool_key(env), http) : Pool.close(http)
    end
  end
end

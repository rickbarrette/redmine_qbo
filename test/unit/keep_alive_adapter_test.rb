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

require 'socket'

# Connections to QuickBooks kept open between requests, against a small local web server
class KeepAliveAdapterTest < ActiveSupport::TestCase
  Pool = RedmineQbo::KeepAliveAdapter::Pool

  def setup
    Pool.clear
    @connections = 0
    @requests = []
    # What the server does with a request, by its number: :answer, or :drop the connection without answering
    @behaviour = Hash.new(:answer)
    @server = TCPServer.new('127.0.0.1', 0)
    @thread = Thread.new do
      loop do
        socket = @server.accept
        @connections += 1
        Thread.new(socket) { |s| serve(s) }
      end
    rescue IOError
      nil
    end
  end

  def teardown
    Pool.clear
    @server.close
    @thread.kill
  end

  def serve(socket)
    while (line = socket.gets)
      length = 0
      while (header = socket.gets) && header != "\r\n"
        length = header.split(':').last.to_i if header =~ /\Acontent-length:/i
      end
      body = socket.read(length)
      @requests << [line.split.first, body]
      break if @behaviour[@requests.size] == :drop

      text = "answer #{@requests.size}"
      socket.write "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: #{text.size}\r\n\r\n#{text}"
    end
  ensure
    socket.close
  end

  # A new Faraday connection each time, as quickbooks-ruby makes
  def http
    Faraday.new("http://127.0.0.1:#{@server.addr[1]}") { |f| f.adapter RedmineQbo::KeepAliveAdapter }
  end

  def test_requests_share_a_connection
    assert_equal ['answer 1', 'answer 2', 'answer 3'], [http.get('/').body, http.post('/', 'x').body, http.get('/').body]
    assert_equal 1, @connections
    assert_equal %w[GET POST GET], @requests.map(&:first)
  end

  def test_https_requests_share_a_connection
    key = OpenSSL::PKey::RSA.new(2048)
    cert = OpenSSL::X509::Certificate.new
    cert.subject = cert.issuer = OpenSSL::X509::Name.parse('/CN=127.0.0.1')
    cert.serial = 1
    cert.version = 2
    cert.not_before = 1.day.ago
    cert.not_after = 1.day.from_now
    cert.public_key = key.public_key
    cert.sign(key, OpenSSL::Digest.new('SHA256'))
    context = OpenSSL::SSL::SSLContext.new
    context.cert = cert
    context.key = key
    server = TCPServer.new('127.0.0.1', 0)
    accepting = Thread.new do
      secure = OpenSSL::SSL::SSLServer.new(server, context)
      loop do
        socket = secure.accept
        @connections += 1
        Thread.new(socket) { |s| serve(s) }
      end
    rescue IOError
      nil
    end
    # As QuickBooks' certificate is checked, with this one trusted
    store = OpenSSL::X509::Store.new.tap { |s| s.add_cert(cert) }
    3.times do
      https = Faraday.new("https://127.0.0.1:#{server.addr[1]}", ssl: { cert_store: store, verify_hostname: false }) do |f|
        f.adapter RedmineQbo::KeepAliveAdapter
      end
      assert_equal 200, https.get('/').status
    end
    assert_equal 1, @connections
  ensure
    Pool.clear
    server&.close
    accepting&.kill
  end

  def test_a_read_is_tried_again_when_the_kept_connection_is_lost
    http.get('/')
    @behaviour[2] = :drop
    assert_equal 'answer 3', http.get('/').body
    assert_equal 2, @connections
  end

  def test_a_save_is_never_sent_twice
    http.get('/')
    @behaviour[2] = :drop
    assert_raises(Faraday::ConnectionFailed) { http.post('/', 'invoice') }
    assert_equal 1, @requests.count { |method, _| method == 'POST' }
    assert_equal 'answer 3', http.get('/').body
  end

  def test_a_read_on_a_new_connection_is_not_tried_again
    @behaviour[1] = :drop
    assert_raises(Faraday::ConnectionFailed) { http.get('/') }
    assert_equal 1, @requests.size
  end

  def test_a_save_only_reuses_a_recent_connection
    start = Pool.now
    http.get('/')
    Pool.stubs(:now).returns(start + 30)
    http.post('/', 'x')
    assert_equal 2, @connections
    http.get('/')
    assert_equal 2, @connections
    Pool.stubs(:now).returns(start + 300)
    http.get('/')
    assert_equal 3, @connections
  end

  def test_threads_never_share_a_connection_at_once
    answers = Array.new(8) { Thread.new { Array.new(5) { http.get('/').body } } }.flat_map(&:value)
    assert_equal 40, answers.uniq.size
  end

  def test_quickbooks_uses_it
    Qbo.construct_oauth2_client
    assert_equal RedmineQbo::KeepAliveAdapter, Quickbooks.http_adapter
  end
end

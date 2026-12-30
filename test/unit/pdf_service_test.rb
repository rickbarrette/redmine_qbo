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

# PDFs are asked for by id, without reading the document first
class PdfServiceTest < ActiveSupport::TestCase
  def setup
    Invoice.where(id: 601).delete_all
    Invoice.create!(id: 601, doc_number: '1234', customer_id: 9101, txn_date: Date.new(2026, 11, 12))
    @service = mock('invoice service')
    QboConnectionService.stubs(:with_qbo_service).yields(@service)
  end

  def pdf(id = 601)
    PdfService.new(entity: Invoice).fetch_pdf(doc_ids: [id])
  end

  def test_the_number_comes_from_redmine
    @service.expects(:fetch_by_id).never
    @service.expects(:pdf).with { |doc| doc.id == 601 }.returns('%PDF-1.4')
    assert_equal ['%PDF-1.4', '1234'], pdf
  end

  # The PDF call answers an expired token with an error page; reading the document raises, so the token is refreshed
  def test_an_answer_that_is_no_pdf_raises_quickbooks_error
    @service.stubs(:pdf).returns('<Fault/>')
    @service.expects(:fetch_by_id).with(601).raises(Quickbooks::AuthorizationFailure)
    assert_raises(Quickbooks::AuthorizationFailure) { pdf }
  end

  def test_a_document_not_in_redmine_is_read_for_its_number
    @service.expects(:fetch_by_id).with(777).returns(Struct.new(:id, :doc_number).new(777, '1300'))
    @service.expects(:pdf).once.returns('%PDF-1.4')
    assert_equal ['%PDF-1.4', '1300'], pdf(777)
  end
end

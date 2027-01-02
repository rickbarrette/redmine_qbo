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
  module Hooks

    # The PDFs the redmine_print_agents plugin may send to an office printer (its Print buttons): each with the page it's
    # at, who may print it (whoever may open that page) and how it's made. Nothing asks without that plugin.
    class PrintDocumentsHookListener < Redmine::Hook::Listener
      include QboErrorHandling

      def print_agents_documents(_context = {})
        [
          { type: 'estimate', path: '/estimates/:id', title: method(:estimate_title), pdf: method(:estimate_pdf) },
          { type: 'invoice', path: '/invoices/:id', title: method(:invoice_title), pdf: method(:invoice_pdf) },
          { type: 'payment', path: '/qbo_payments/:id/pdf', title: method(:payment_title), pdf: method(:payment_pdf) },
          { type: 'refund', path: '/qbo_refunds/:id/pdf', title: method(:refund_title), pdf: method(:refund_pdf) },
          { type: 'parts_sheet', path: '/qbo_estimates/:id/parts_sheet', title: method(:parts_sheet_title), pdf: method(:parts_sheet_pdf) }
        ]
      end

      private

      def estimate_title(id, user)
        estimate = Estimate.find_by(id: id)
        # Like its page: one that isn't in Redmine yet is looked up, for those who may open any estimate
        estimate ||= sync_estimate(id) if RedmineQboBilling.estimate_viewer?(user)
        titled(:label_estimate, estimate.doc_number) if estimate && RedmineQboBilling.estimate_pdf_allowed?(estimate, user)
      end

      def sync_estimate(id)
        Estimate.sync_by_id(id)
        Estimate.find_by(id: id)
      rescue StandardError => e
        Rails.logger.info "[PrintDocuments] Estimate #{id} isn't there: #{e.class}"
        nil
      end

      def estimate_pdf(id, _view)
        from_quickbooks { PdfService.new(entity: Estimate).fetch_pdf(doc_ids: [id]).first }
      end

      def invoice_title(id, user)
        titled(:label_invoice, Invoice.where(id: id).pick(:doc_number)) if RedmineQboBilling.invoice_pdfs_allowed?([id], user)
      end

      def invoice_pdf(id, _view)
        from_quickbooks { PdfService.new(entity: Invoice).fetch_pdf(doc_ids: [id]).first }
      end

      def payment_title(id, user)
        titled(:label_payment_receipt, id) if may_open?(user, 'qbo_payments', 'pdf')
      end

      def payment_pdf(id, _view)
        from_quickbooks { RedmineQboBilling::PaymentWriter.pdf(id) }
      end

      def refund_title(id, user)
        titled(:label_refund, id) if may_open?(user, 'qbo_refunds', 'pdf') && QboRefund.exists?(id: id)
      end

      def refund_pdf(id, _view)
        RedmineQboBilling::RefundPdf.new(QboRefund.find(id)).render
      end

      def parts_sheet_title(id, user)
        return unless may_open?(user, 'qbo_estimates', 'parts_sheet')

        titled(:button_parts_sheet, Estimate.where(id: id).pick(:doc_number))
      end

      def parts_sheet_pdf(id, view)
        from_quickbooks { RedmineQboBilling::PartsSheetPdf.of_estimate(id, url: view.edit_qbo_estimate_url(id)).render }
      end

      def titled(label, number)
        [l(label), number.presence].compact.join(' ')
      end

      def may_open?(user, controller, action)
        user.allowed_to?({ controller: controller, action: action }, nil, global: true)
      end

      def from_quickbooks
        yield
      rescue *QBO_ERRORS => e
        { error: qbo_message(e) }
      end
    end

  end
end

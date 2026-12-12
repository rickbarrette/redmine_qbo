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
  # Wiki macros that link a QuickBooks document by its number:
  #
  #   {{estimate(1068)}} -- an estimate; written into issue descriptions created from an estimate
  #   {{invoice(1234)}}  -- an invoice
  #
  # A typed {{estimate}} or {{invoice}} in a description or note becomes these when the issue is saved (see
  # IssueMacros). Left without a number they link the issue's own estimate, or all of its invoices.
  #
  # Users who may write that kind of document go to its editor; everyone else to its PDF, which checks what
  # they may see. A document that isn't cached here shows as its number, unlinked.
  module DocumentMacros
    def self.register
      Redmine::WikiFormatting::Macros.register do
        desc "Links a QuickBooks estimate by its number. Example:\n\n" \
             "{{estimate(1068)}}\n\n" \
             "{{estimate}} -- the issue's own estimate"
        macro :estimate do |obj, args|
          RedmineQbo::DocumentMacros.estimate(self, obj, args.first.to_s.strip)
        end

        desc "Links a QuickBooks invoice by its number. Example:\n\n" \
             "{{invoice(1234)}}\n\n" \
             "{{invoice}} -- the issue's invoices"
        macro :invoice do |obj, args|
          RedmineQbo::DocumentMacros.invoice(self, obj, args.first.to_s.strip)
        end
      end
    end

    def self.estimate(view, obj, number)
      estimate = number.present? ? Estimate.find_by(doc_number: number) : issue_for(obj)&.estimate
      return ERB::Util.html_escape(number) unless estimate

      path = RedmineQboBilling.writer? ? view.edit_qbo_estimate_path(estimate.id) : view.estimate_path(estimate.id)
      link(view, 'Estimate', estimate.doc_number.presence || number, path)
    end

    def self.invoice(view, obj, number)
      invoices = number.present? ? Invoice.where(doc_number: number).limit(1).to_a : issue_for(obj)&.invoices.to_a
      return ERB::Util.html_escape(number) if invoices.empty?

      view.safe_join(invoices.map do |invoice|
        path = RedmineQboBilling.invoice_writer? ? view.edit_qbo_invoice_path(invoice.id) : view.invoice_path(invoice.id)
        link(view, 'Invoice', invoice.doc_number.presence || number, path)
      end, ', ')
    end

    def self.link(view, kind, label, path)
      view.link_to(label, path, class: "qbo-#{kind.downcase}", title: "#{kind} #{label}")
    end

    # The issue whose description or note is being shown
    def self.issue_for(obj)
      return obj if obj.is_a?(Issue)

      obj.journalized if obj.is_a?(Journal) && obj.journalized.is_a?(Issue)
    end
  end
end

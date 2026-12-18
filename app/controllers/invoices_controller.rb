#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
class InvoicesController < ApplicationController
  include AuthHelper

  # PDFs: logged-in users with a billing permission (RedmineQboBilling.invoice_viewer?), other logged-in users for
  # the invoices on issues they can see, and share-link customers for their issue's invoices.
  # Redmine's own login check is replaced by require_login_or_customer_token for these actions.
  skip_before_action :check_if_login_required, only: [:show, :doc]
  before_action :require_login_or_customer_token, only: [:show, :doc]
  before_action :authorize_customer_invoices, only: [:show, :doc]
  before_action :authorize_user_invoices, only: [:show, :doc]

  # Syncing is admin-only
  before_action :require_admin, only: :sync

  # The link sent to someone (?id=): users who may write invoices go to the invoice in Redmine; everyone else gets
  # the PDF (the checks above have already let them open it). Like EstimatesController#doc.
  def doc
    return render_404 unless invoice_ids.one?
    return redirect_to(edit_qbo_invoice_path(invoice_ids.first)) if User.current.logged? && RedmineQboBilling.invoice_writer?

    show
  end

  # Displays the invoice PDF in the browser or redirects with an error if not found.
  def show
    log "Processing request for #{request.original_url}"

    pdf, ref = PdfService.new(entity: Invoice).fetch_pdf(doc_ids: invoice_ids)

    send_data pdf, filename: "invoice #{ref}.pdf", disposition: :inline, type: "application/pdf"

  rescue *QboErrorHandling::BUSY_ERRORS => e
    log "Invoice PDF failure: #{e.class}"
    redirect_back fallback_location: root_path, flash: { error: I18n.t(:error_qbo_busy) }
  rescue StandardError => e
    log "Invoice PDF failure: #{e.message}"
    redirect_back fallback_location: root_path, flash: { error: I18n.t(:notice_invoice_not_found) }
  end

  def sync
    Invoice.sync
    redirect_back fallback_location: home_path, flash: { notice: I18n.t(:label_syncing) }
  end

  private

  def invoice_ids
    @invoice_ids ||= Array(params[:invoice_ids] || params[:id]).map(&:to_s).reject(&:blank?)
  end

  # Share-link customers may only open invoices attached to their issue
  def authorize_customer_invoices
    return true unless customer_token_only?

    allowed = customer_token.issue&.invoice_ids.to_a.map(&:to_s)
    render_403 if invoice_ids.empty? || (invoice_ids - allowed).any?
  end

  # Logged-in users: a billing permission, or invoices attached to issues they can see
  def authorize_user_invoices
    return true unless User.current.logged?

    render_403 unless invoice_pdfs_allowed?(invoice_ids)
  end

  # Logs messages with a consistent prefix for easier debugging.
  def log(msg)
    Rails.logger.info "[InvoiceController] #{msg}"
  end
end
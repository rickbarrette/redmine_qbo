#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Writes, edits and emails QuickBooks estimates from Redmine, on a page laid out like QuickBooks' estimate screen.
class QboEstimatesController < ApplicationController
  include QboErrorHandling
  include QboDraftHandling

  before_action :require_admin, only: :refresh_company
  before_action :authorize_global, except: :refresh_company
  before_action :require_sender_for_save_and_send, only: [:create, :update]
  before_action :load_issue_preview, only: [:issues_preview, :create_issues]

  helper :projects
  helper :custom_fields
  helper :qbo_estimate_history

  # A blank estimate, a copy of another one (?duplicate=<estimate id>), a draft (?draft_id=, see QboDraft), or one
  # started from a template (?template_id=, see QboEstimateTemplate; with ?customer_id= too) or from an issue (?issue_id=)
  def new
    if params[:draft_id].present?
      return draft_missing unless find_draft('estimate')
      @form = form_from_draft(@draft)
    elsif params[:duplicate].present?
      @form = RedmineQboBilling::EstimateWriter.duplicate_form(params[:duplicate], user: User.current)
    elsif params[:issue_id].present?
      issue = Issue.visible.find_by(id: params[:issue_id])
      return render_404 unless issue

      @form = RedmineQboBilling::EstimateWriter.issue_form(issue, user: User.current)
    else
      customer = Customer.find_by(id: params[:customer_id]) if params[:customer_id].present?
      @form = RedmineQboBilling::EstimateWriter.new_form(customer: customer, user: User.current)
      apply_template(params[:template_id]) if params[:template_id].present?
    end
    load_customer_drafts('estimate', @form.customer_id)
  rescue *QBO_ERRORS => e
    flash[:error] = ERB::Util.h(qbo_message(e))
    redirect_back_or_default home_path
  end

  def create
    find_draft('estimate')
    return save_draft('estimate', estimate_params) if params[:save_draft].present?

    @form = RedmineQboBilling::EstimateForm.from_params(estimate_params)
    # Shown again if the save fails; the sales person is always the user creating the estimate
    @form.sales_person = User.current.name
    return show_invalid(:new) unless @form.valid?

    saved = RedmineQboBilling::EstimateWriter.save(@form, user: User.current)
    store_source_notes(saved)
    discard_draft
    finish_save(saved, l(:notice_estimate_saved_in_quickbooks, number: saved.doc_number))
  rescue *QBO_ERRORS => e
    show_error(e, :new)
  end

  # ?unlock=1 opens an estimate linked to an issue for editing anyway (after the editor's confirmation)
  def edit
    @form = RedmineQboBilling::EstimateWriter.load(params[:id])
    @linked_issues = RedmineQboBilling::EstimateWriter.linked_issues(@form.id).visible.to_a
    unlock_form if unlock?
    # "Update estimate sourcing notes" without Write estimates: read-only, with the sourcing notes box under it
    unless RedmineQboBilling.writer?
      @form.read_only = true
      @form.locked ||= :read_only
    end
  rescue *QBO_ERRORS => e
    flash[:error] = ERB::Util.h(qbo_message(e))
    redirect_back_or_default home_path
  end

  def update
    @form = RedmineQboBilling::EstimateForm.from_params(estimate_params, id: params[:id])
    @form.sales_person = params.dig(:estimate, :sales_person).to_s
    unlock_form if unlock?
    return show_invalid(:edit) unless @form.valid?

    saved = RedmineQboBilling::EstimateWriter.save(@form, user: User.current, unlock: unlock?)
    store_source_notes(saved)
    finish_save(saved, l(:notice_estimate_saved_in_quickbooks, number: saved.doc_number))
  rescue RedmineQboBilling::EstimateWriter::Conflict => e
    @conflict = true
    show_error(e, :edit)
  rescue *QBO_ERRORS => e
    show_error(e, :edit)
  end

  # Saves only the lines' sourcing notes (Redmine only, nothing goes to QuickBooks), so they can still be written
  # once the estimate is locked: linked to an issue, billed or with bundles, or opened by someone who may only update
  # its sourcing notes. The locked editor posts its lines (estimate[lines]: each line's id and source_note; the
  # rest of the line is disabled there and isn't sent).
  def source_notes
    lines = params.dig(:estimate, :lines)
    lines = lines.respond_to?(:to_unsafe_h) ? lines.to_unsafe_h.values : []
    notes = lines.select { |line| line.is_a?(Hash) && line['id'].present? }
                 .to_h { |line| [line['id'].to_s, line['source_note'].to_s] }
    RedmineQboBilling::EstimateWriter.save_source_notes(params[:id], notes, comment: params[:journal_notes], user: User.current)
    flash[:notice] = l(:notice_source_notes_saved)
    redirect_to edit_qbo_estimate_path(params[:id])
  rescue *QBO_ERRORS => e
    flash[:error] = ERB::Util.h(qbo_message(e))
    redirect_to edit_qbo_estimate_path(params[:id])
  end

  # Ticks or clears Ordered or Received on one of the estimate's part lines (Redmine only, saved as it's ticked,
  # also while the estimate is locked): params line_id, status (ordered|received), value (1|0). Answers the
  # line's status for its row and badges.
  def part_status
    status = params[:status].to_s
    return head(:unprocessable_entity) unless QboEstimateLineNote::STATUSES.include?(status)

    record = RedmineQboBilling::EstimateWriter.set_part_status(params[:id], params[:line_id], status, params[:value].to_s == '1',
                                                               user: User.current)
    return render(json: { error: l(:notice_estimate_not_found) }, status: :not_found) unless record

    format = helpers.method(:format_time)
    render json: { line_id: record.line_id, status: record.status, ordered: record.ordered?, received: record.received?,
                   ordered_title: record.status_title('ordered', format), received_title: record.status_title('received', format),
                   messages: part_received_messages(record), history: sourcing_history(params[:id]) }
  rescue *QBO_ERRORS => e
    render json: { error: qbo_message(e) }, status: :unprocessable_entity
  end

  # Every estimate with parts ordered but not received yet, and those parts
  def on_order
    @estimates = QboEstimateLineNote.on_order_by_estimate
  end

  # Adds an entry to the estimate's sourcing history (params journal_notes), without saving anything else on its page.
  # Answers the history to show.
  def add_journal
    return head(:unprocessable_entity) if params[:journal_notes].blank?

    RedmineQboBilling::EstimateWriter.add_journal(params[:id], params[:journal_notes], user: User.current)
    render json: { history: sourcing_history(params[:id]) }
  rescue *QBO_ERRORS => e
    render json: { error: qbo_message(e) }, status: :unprocessable_entity
  end

  # The estimate's parts order sheet (PDF): its parts with their sourcing notes and Ordered / Received boxes, and a QR
  # code that opens the estimate
  def parts_sheet
    form = RedmineQboBilling::EstimateWriter.load(params[:id])
    work_orders = RedmineQboBilling::EstimateWriter.linked_issues(form.id).visible.order(:id).to_a
    sheet = RedmineQboBilling::PartsSheetPdf.new(form, url: edit_qbo_estimate_url(form.id), work_orders: work_orders,
                                                 stamps: RedmineQboBilling::PartsSheetPdf.hook_stamps(form))
    send_data sheet.render, filename: sheet.filename, type: 'application/pdf', disposition: :inline
  rescue *QBO_ERRORS => e
    flash[:error] = ERB::Util.h(qbo_message(e))
    redirect_back_or_default home_path
  end

  # Marks the estimate Pending, Accepted or Rejected in QuickBooks (params status), from its page or a list of
  # estimates to follow up (back_url)
  def update_status
    saved = RedmineQboBilling::EstimateWriter.set_status(params[:id], params[:status].to_s, user: User.current)
    flash[:notice] = ERB::Util.h(l(:notice_estimate_status_changed, number: saved.doc_number, status: saved.txn_status))
    redirect_back_or_default edit_qbo_estimate_path(params[:id])
  rescue *QBO_ERRORS => e
    flash[:error] = ERB::Util.h(qbo_message(e))
    redirect_back_or_default edit_qbo_estimate_path(params[:id])
  end

  # Turns follow-ups off or back on for an estimate (params follow_up: 0 or 1). Kept in Redmine only: nothing is sent
  # to QuickBooks.
  def update_follow_up
    estimate = Estimate.find_by(id: params[:id])
    return render_404 unless estimate

    follow_up = params[:follow_up].to_s == '1'
    RedmineQboBilling::EstimateFollowUps.set(estimate.id, follow_up)
    flash[:notice] = ERB::Util.h(l(follow_up ? :notice_estimate_follow_up_on : :notice_estimate_follow_up_off, number: estimate.doc_number))
    redirect_back_or_default edit_qbo_estimate_path(estimate.id)
  end

  # Emails an estimate that's already saved (e.g. resending it)
  def send_email
    sent = RedmineQboBilling::EstimateWriter.send_email(params[:id], params[:email])
    flash[:notice] = ERB::Util.h(l(:notice_estimate_sent, number: sent.doc_number, email: sent.bill_email&.address || params[:email]))
    redirect_to edit_qbo_estimate_path(params[:id])
  rescue *QBO_ERRORS => e
    flash[:error] = ERB::Util.h(qbo_message(e))
    redirect_to edit_qbo_estimate_path(params[:id])
  end

  # Preview of the issues that can be created from the estimate's labor lines. Each line gets a tracker and
  # (optionally) a template before anything is created. Plugins fill in defaults through
  # :qbo_billing_issue_defaults (e.g. redmine_qbo_calendar: the appointment's dates and technician).
  def issues_preview
  end

  # Creates the issues selected on the preview page, all or nothing
  def create_issues
    @rows = params[:lines].respond_to?(:to_unsafe_h) ? params[:lines].to_unsafe_h : {}
    @custom_field_values = submitted_custom_field_values
    # A parent was entered but can't be used: create nothing rather than top-level issues
    created = @parent_issue_error ? [] : @builder.create_issues(project: @target_project, rows: @rows, custom_field_values: @custom_field_values)

    if created.any?
      Redmine::Hook.call_hook(:qbo_billing_issues_created, { estimate: @estimate, issues: created, params: params })
      # The work is going ahead: a pending estimate becomes Accepted in QuickBooks
      accepted = RedmineQboBilling::EstimateWriter.accept(@estimate.id, user: User.current)
      flash[:notice] = l(:notice_estimate_issues_created, count: created.size)
      flash[:notice] += " #{l(:notice_estimate_accepted, number: @estimate.doc_number)}" if accepted.accepted?
      flash[:warning] = ERB::Util.h(l(:warning_estimate_not_accepted, number: @estimate.doc_number, message: accepted.message)) if accepted.failed?
      redirect_to @return_path
    else
      # Rebuild the fields so the form keeps what was entered
      @field_set = RedmineQboBilling::IssueFieldSet.new(project: @target_project, trackers: @trackers,
                                                        values: @custom_field_values)
      render :issues_preview, status: :unprocessable_entity
    end
  end

  # Customer details for the editor when a customer is picked: email, billing address and the suggestions
  # plugins give for the custom field boxes (RedmineQboBilling.field_options)
  def customer_info
    customer = Customer.find_by(id: params[:customer_id])
    return render(json: {}, status: :not_found) unless customer

    info = {
      id: customer.id,
      name: customer.name,
      email: RedmineQboBilling::EstimateWriter.customer_email(customer),
      billing_address: RedmineQboBilling::EstimateWriter.customer_address(customer),
      taxable: RedmineQboBilling::SalesTax.customer_taxable?(customer),
      field_options: RedmineQboBilling.field_options(customer)
    }
    # A new invoice warns about the customer's open issues
    if params[:document] == 'invoice'
      info[:open_issues_html] = render_to_string(partial: 'qbo_invoices/open_issues', formats: [:html],
                                                 locals: { customer: customer })
    end
    render json: info
  end

  # Product/service search for the line table (the QuickBooks item list)
  def items

    term = "%#{ActiveRecord::Base.sanitize_sql_like(params[:q].to_s.strip)}%"
    items = Item.sellable
                .where("name LIKE :t OR sku LIKE :t OR description LIKE :t", t: term)
                .order(:name)
                .limit(25)

    render json: items.map { |item|
      { id: item.id, name: item.name, sku: item.sku, description: item.description,
        price: item.unit_price&.to_s, taxable: item.taxable != false }
    }
  end

  # Re-reads the QuickBooks custom fields and estimate settings (e.g. after renaming a custom field)
  def refresh_company
    RedmineQboBilling::Company.refresh!
    flash[:notice] = l(:notice_estimate_settings_refreshed)
    redirect_back_or_default home_path
  end

  private

  # The entries of the estimate's sourcing history as HTML, for the page to show again
  def sourcing_history(estimate_id)
    render_to_string(partial: 'qbo_estimates/history_entries', formats: [:html], locals: { estimate_id: estimate_id })
  end

  # Tells the other plugins a part has just been marked Received (:qbo_estimate_part_received), and returns what they
  # did, to show the user. The tick is saved by now: a problem here is a message, not an error.
  def part_received_messages(record)
    return [] unless record.saved_change_to_received_at? && record.received?

    # Reads the estimate from QuickBooks, so only when a plugin asks, and once
    answer = nil
    all_received = lambda do
      answer = RedmineQboBilling::EstimateWriter.all_parts_received?(record.estimate_id) if answer.nil?
      answer
    end
    Redmine::Hook.call_hook(:qbo_estimate_part_received, { estimate_id: record.estimate_id.to_s, all_received: all_received })
                 .flatten.compact.map(&:to_s).reject(&:empty?)
  rescue *QBO_ERRORS => e
    [l(:warning_parts_received_not_checked, error: qbo_message(e))]
  end

  # Everything the issues preview needs: the local estimate, defaults from other plugins, the target project,
  # its trackers, templates and custom fields
  def load_issue_preview
    @estimate = Estimate.find_by(id: params[:id])
    unless @estimate
      EstimateSyncService.new.sync_by_id(params[:id])
      @estimate = Estimate.find_by(id: params[:id])
    end
    return render_404 unless @estimate

    load_parent_issue

    @defaults = build_defaults
    @return_path = @defaults[:return_path].presence || edit_qbo_estimate_path(@estimate.id)
    @return_label = @defaults[:return_label].presence || "#{l(:label_estimate)} ##{@estimate.doc_number}"
    @available_projects = Project.allowed_to(User.current, :add_issues).sorted.to_a

    # A project chosen on the page wins, then the parent issue's, then the one from another plugin (e.g. the
    # appointment's), then the default project from the settings, then the first project the user can add issues to
    chosen = @available_projects.detect { |p| p.id == params[:project_id].to_i } if params[:project_id].present?
    from_parent = @parent_issue.project if @parent_issue && @available_projects.include?(@parent_issue.project)
    from_hook = @defaults[:project] if @available_projects.include?(@defaults[:project])
    default_project = @available_projects.detect { |p| p.id == RedmineQboBilling::EstimateIssueBuilder.default_project_id }
    @target_project = chosen || from_parent || from_hook || default_project || @available_projects.first
    return deny_access unless @target_project

    # Subtasks need the "Manage subtasks" permission in the project they're created in
    @can_add_subtasks = User.current.allowed_to?(:manage_subtasks, @target_project)
    if @parent_issue && !@can_add_subtasks
      @parent_issue_error = l(:error_estimate_parent_not_allowed, project: @target_project.name)
      @parent_issue = nil
      @defaults = build_defaults
    end
    @builder = RedmineQboBilling::EstimateIssueBuilder.new(@estimate, defaults: @defaults, parent: @parent_issue)

    @trackers = Issue.allowed_target_trackers(@target_project, User.current).to_a
    @default_tracker = @trackers.detect { |t| t.id == RedmineQboBilling::EstimateIssueBuilder.default_tracker_id } || @trackers.first
    @templates = RedmineQboBilling::IssueTemplateSupport.templates_for(@target_project)
    # With a parent issue, the shared fields start out with the parent's values
    @field_set = RedmineQboBilling::IssueFieldSet.new(project: @target_project, trackers: @trackers,
                                                      values: parent_custom_field_values)
    @rows ||= {}
  rescue *QBO_ERRORS => e
    flash[:error] = ERB::Util.h(qbo_message(e))
    redirect_back_or_default home_path
  end

  # The optional parent issue (parent_issue_id, "#123" or "123"): the new issues become its subtasks.
  # Only an issue the user can see; an unknown one is reported and nothing is created.
  def load_parent_issue
    @parent_issue_id = params[:parent_issue_id].to_s.delete('#').strip
    return if @parent_issue_id.blank?

    @parent_issue = Issue.visible.find_by(id: @parent_issue_id.to_i) if @parent_issue_id.match?(/\A\d+\z/)
    @parent_issue_error = l(:error_estimate_parent_not_found, id: @parent_issue_id) unless @parent_issue
  end

  # What the new issues start from:
  # - dates: another plugin's (e.g. the appointment's), else the parent issue's
  # - plugins' own fields: what they return for :qbo_billing_issue_defaults (they're given the parent issue)
  # Values posted with the form (the dates, plugins' fields) win.
  def build_defaults
    parent_dates = @parent_issue ? { start_date: @parent_issue.start_date, due_date: @parent_issue.due_date }.compact : {}
    parent_dates.merge(issue_defaults.compact).merge(submitted_plugin_fields).merge(submitted_dates)
  end

  # The Start date / Due date entered on the page, only when the form was posted. A blank one means no date.
  def submitted_dates
    return {} unless request.post? && params[:issue_dates].respond_to?(:to_unsafe_h)

    values = params[:issue_dates].to_unsafe_h
    %w[start_date due_date].each_with_object({}) do |key, dates|
      dates[key.to_sym] = parse_date(values[key]) if values.key?(key)
    end
  end

  def parse_date(value)
    Date.iso8601(value.to_s.strip) if value.present?
  rescue ArgumentError
    nil
  end

  # The parent issue's custom field values the user can see, to start the shared fields from: { id => value }
  def parent_custom_field_values
    return {} unless @parent_issue

    @parent_issue.visible_custom_field_values.each_with_object({}) do |custom_value, values|
      next if Array(custom_value.value).all?(&:blank?)

      values[custom_value.custom_field_id.to_s] = custom_value.value
    end
  end

  # What plugins return for :qbo_billing_issue_defaults, merged (each fills in its own keys)
  def issue_defaults
    results = Redmine::Hook.call_hook(:qbo_billing_issue_defaults,
                                      { estimate: @estimate, params: params, parent_issue: @parent_issue })
    results.select { |r| r.is_a?(Hash) }.reduce({}) { |merged, r| merged.merge(r.symbolize_keys) }
  end

  # Plugins' own fields on the preview form (issue_plugin_fields[...], drawn by :view_qbo_estimate_issues_form),
  # only when the form was posted, e.g. { some_plugin_field: "5" }
  def submitted_plugin_fields
    return {} unless request.post?

    values = params[:issue_plugin_fields]
    values.respond_to?(:to_unsafe_h) ? values.to_unsafe_h.to_h.transform_keys(&:to_sym).transform_values(&:to_s) : {}
  end

  # The shared custom field values from the preview form: { custom_field_id => value }
  def submitted_custom_field_values
    values = params.dig(:issue, :custom_field_values)
    values.respond_to?(:to_unsafe_h) ? values.to_unsafe_h : {}
  end

  def estimate_params
    params.require(:estimate).permit(
      :sync_token, :total_tax, :tax_rate, :discount, :email_status, :txn_status,
      *RedmineQboBilling::EstimateForm::HEADER_ATTRIBUTES,
      custom_fields: {},
      lines: RedmineQboBilling::EstimateForm::Line::PARAMS
    )
  end

  # A new estimate's lines and notes from a template, priced today
  def apply_template(id)
    template = QboEstimateTemplate.find_by(id: id)
    return flash.now[:error] = l(:error_qbo_template_not_found) unless template

    @estimate_template = template
    @form.lines = template.lines + Array.new(1) { RedmineQboBilling::EstimateForm::Line.new(quantity: '', taxable: true) }
    @form.customer_memo = template.customer_memo if template.customer_memo.present?
    @form.private_note = template.private_note if template.private_note.present?
    missing = template.missing_items
    flash.now[:warning] = ERB::Util.h(l(:text_qbo_template_missing_items, items: missing.join(', '))) if missing.any?
  end

  # The estimate is in QuickBooks either way, so a note that can't be kept only logs
  def store_source_notes(saved)
    QboEstimateLineNote.store(@form, saved, comment: params[:journal_notes], user: User.current)
  rescue StandardError => e
    Rails.logger.error "[RedmineQboBilling] Estimate #{saved.id}: sourcing notes not saved: #{e.message}"
    flash[:warning] = l(:error_source_notes_not_saved)
  end

  def unlock?
    params[:unlock].to_s == '1'
  end

  # Shows an estimate linked to an issue editable, for users allowed to. EstimateWriter.save checks again.
  def unlock_form
    return unless RedmineQboBilling.linked_estimate_editor?

    @linked_issues ||= RedmineQboBilling::EstimateWriter.linked_issues(@form.id).visible.to_a
    return unless @form.locked == :linked ||
                  (@form.locked.nil? && RedmineQboBilling::EstimateWriter.locking_issues(@form.id).exists?)

    @form.locked = nil
    @form.unlocked = true
  end

  def save_and_send?
    params[:save_and_send].present?
  end

  def require_sender_for_save_and_send
    deny_access if save_and_send? && !RedmineQboBilling.sender?
  end

  # After saving: email it if asked, then reopen the saved estimate
  def finish_save(saved, notice)
    if save_and_send?
      begin
        sent = RedmineQboBilling::EstimateWriter.send_email(saved.id, @form.email)
        notice = l(:notice_estimate_saved_and_sent, number: sent.doc_number, email: sent.bill_email&.address || @form.email)
      rescue *QBO_ERRORS => e
        flash[:error] = ERB::Util.h(l(:error_estimate_saved_not_sent, message: qbo_message(e)))
      end
    end
    flash[:notice] = ERB::Util.h(notice)
    redirect_to edit_qbo_estimate_path(saved.id)
  end

  def show_error(error, view)
    logger.warn "[RedmineQboBilling] #{error.class}: #{qbo_message(error)}"
    @form.errors.add(:base, qbo_message(error))
    show_invalid(view)
  end

  # Shows the form again with what was typed. Empty rows are dropped so the line numbers in the
  # error messages match the table, and the billing address (display only) is looked up again.
  def show_invalid(view)
    @form.lines = @form.filled_lines
    customer = Customer.find_by(id: @form.customer_id) if @form.customer_id.present?
    @form.billing_address = RedmineQboBilling::EstimateWriter.customer_address(customer) if customer
    render view, status: :unprocessable_entity
  end
end

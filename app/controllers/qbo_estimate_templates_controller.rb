#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Named estimate templates (QboEstimateTemplate): the list, saving the estimate editor's lines as one (from the
# editor, without leaving it), editing one on the estimate editor (its lines, notes and name), the lines priced
# today for the editor to insert, and deleting
class QboEstimateTemplatesController < ApplicationController

  before_action :authorize_global
  before_action :find_template, only: [:show, :edit, :update, :destroy]

  def index
    @templates = QboEstimateTemplate.sorted.includes(:user).to_a
  end

  # JSON for the editor's Insert template
  def show
    render json: @template.as_editor_json
  end

  # From the editor's Save as template: the posted estimate fields under a name. A name that's taken is only
  # replaced when the editor confirmed it (overwrite=1).
  def create
    template = QboEstimateTemplate.where('LOWER(name) = ?', params[:template_name].to_s.squish.downcase).first
    if template && params[:overwrite].to_s != '1'
      return render json: { exists: true, message: l(:text_qbo_template_exists, name: template.name) }, status: :conflict
    end

    template ||= QboEstimateTemplate.new
    template.name = params[:template_name]
    template.fields = estimate_params
    template.user = User.current
    if template.save
      render json: { id: template.id, name: template.name, message: l(:notice_qbo_template_saved, name: template.name) }
    else
      render json: { message: template.errors.full_messages.join(', ') }, status: :unprocessable_entity
    end
  end

  # The estimate editor with the template's lines (priced today) and notes, and its name instead of the customer
  def edit
    @form = editor_form(@template.lines, @template.customer_memo, @template.private_note)
    missing = @template.missing_items
    flash.now[:warning] = ERB::Util.h(l(:text_qbo_template_missing_items, items: missing.join(', '))) if missing.any?
  end

  def update
    @template.name = params[:template_name]
    @template.fields = estimate_params
    @template.user = User.current
    if @template.save
      flash[:notice] = ERB::Util.h(l(:notice_qbo_template_saved, name: @template.name))
      redirect_to qbo_estimate_templates_path
    else
      # Shown again as posted, with what's wrong (e.g. a name another template has)
      posted = RedmineQboBilling::EstimateForm.from_params(estimate_params.to_h)
      @form = editor_form(posted.lines.reject(&:blank?), posted.customer_memo, posted.private_note)
      flash.now[:error] = ERB::Util.h(@template.errors.full_messages.join(', '))
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @template.destroy
    flash[:notice] = ERB::Util.h(l(:notice_qbo_template_deleted, name: @template.name))
    redirect_to qbo_estimate_templates_path
  end

  private

  def editor_form(lines, customer_memo, private_note)
    spare = RedmineQboBilling::EstimateForm::Line.new(quantity: '', taxable: true)
    RedmineQboBilling::EstimateForm.new(lines: lines + [spare], customer_memo: customer_memo, private_note: private_note)
  end

  def find_template
    @template = QboEstimateTemplate.find_by(id: params[:id])
    return if @template

    respond_to do |format|
      format.json { render json: { message: l(:error_qbo_template_not_found) }, status: :not_found }
      format.html do
        flash[:error] = l(:error_qbo_template_not_found)
        redirect_to qbo_estimate_templates_path
      end
    end
  end

  def estimate_params
    params.fetch(:estimate, {}).permit(:customer_memo, :private_note, lines: RedmineQboBilling::EstimateForm::Line::PARAMS)
  end
end

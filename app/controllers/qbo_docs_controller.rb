#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# The plugins' staff guide (RedmineQbo::Docs) as pages of a project's wiki, so {{qbo_doc_index}} works without
# a wiki page for every doc. Anyone who may read the project's wiki may read it.
class QboDocsController < ApplicationController
  menu_item :wiki

  before_action :find_project_by_project_id
  before_action :authorize_wiki

  helper :wiki

  def index
    @renderer = RedmineQbo::Docs::Renderer.new(view_context)
  end

  def show
    @page = RedmineQbo::Docs.find("#{params[:source]}/#{params[:page]}")
    return render_404 unless @page

    pages = @page.source.pages
    position = pages.index { |page| page.name == @page.name }
    @previous = pages[position - 1] if position.positive?
    @next = pages[position + 1]
  end

  private

  def authorize_wiki
    deny_access unless @project.wiki && User.current.allowed_to?(:view_wiki_pages, @project)
  end
end

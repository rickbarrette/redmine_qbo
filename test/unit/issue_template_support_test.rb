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


# The issue templates offered when creating issues from an estimate (needs redmine_issue_templates)
class IssueTemplateSupportTest < ActiveSupport::TestCase
  Support = RedmineQboBilling::IssueTemplateSupport

  def setup
    skip 'redmine_issue_templates is not installed' unless Support.installed?

    @settings = Setting.plugin_redmine_issue_templates
    @author = User.generate!
    @trackers = [Tracker.generate!, Tracker.generate!]
    @project = Project.generate!(trackers: @trackers)
    @project.enable_module!(:issue_templates)
    @chosen = global('Chosen for the project', @trackers.first, projects: [@project])
    @other = global('Not chosen for it', @trackers.first)
    @disabled = global('Disabled', @trackers.first, enabled: false)
  end

  def teardown
    Setting.plugin_redmine_issue_templates = @settings if @settings
  end

  def global(title, tracker, **attributes)
    GlobalIssueTemplate.create!(title: title, tracker: tracker, author: @author, description: 'Text', enabled: true, **attributes)
  end

  def apply_to_all(value)
    Setting.plugin_redmine_issue_templates = { 'apply_global_template_to_all_projects' => value }
  end

  def titles
    Support.templates_for(@project).map(&:title).sort
  end

  def test_only_the_projects_global_templates_without_the_setting
    apply_to_all('0')
    assert_equal ['Chosen for the project'], titles
  end

  def test_every_enabled_global_template_when_they_apply_to_all_projects
    apply_to_all('true')
    assert_equal ['Chosen for the project', 'Not chosen for it'], titles
    assert_equal @other.title, Support.find("global:#{@other.id}", @project).title
  end

  def test_project_templates_replace_the_global_ones_of_their_tracker_when_those_apply_to_all
    apply_to_all('true')
    global('Second tracker', @trackers.last)
    IssueTemplate.create!(title: 'Own', project: @project, tracker: @trackers.first, author: @author, description: 'Text', enabled: true)
    assert_equal ['Own', 'Second tracker'], titles
  end
end

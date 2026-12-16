#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

module RedmineQbo
  module Hooks

    class ViewHookListener < Redmine::Hook::ViewListener

      # Load the javascript to support the autocomplete forms
      def view_layouts_base_html_head(context = {})
        safe_join([
          javascript_include_tag( 'autocomplete.js', plugin: :redmine_qbo),
          javascript_include_tag( 'checkbox_controller.js', plugin: :redmine_qbo),
          stylesheet_link_tag( 'autocomplete', plugin: :redmine_qbo),
          stylesheet_link_tag( 'connect_banner', plugin: :redmine_qbo)
        ])
      end

      # While QuickBooks isn't connected, a bar across the top of every page says so (none of the QuickBooks
      # features work without it), with the Connect button for admins. Not on the plugin's own settings page,
      # which has its own connect controls, nor on the connect pages themselves.
      def view_layouts_base_body_top(context = {})
        return '' unless User.current.logged?

        controller = context[:controller]
        return '' if controller.is_a?(QboController)
        return '' if controller.is_a?(SettingsController) && controller.params[:id] == 'redmine_qbo'
        return '' if Qbo.exists?

        context[:hook_caller].send(:render, partial: 'qbo/connect_banner')
      end

      render_on :view_layouts_base_sidebar, partial: "qbo/sidebar"
      render_on :view_layouts_base_body_bottom, partial: "qbo/footer"
    end

  end
end
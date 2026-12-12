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
  module Patches
    module QueryPatch
      extend ActiveSupport::Concern

      def base_scope
        scope = super

        if filters['customer_name'].present?
          scope = scope.left_outer_joins(:customer)
        end

        if has_column?(:customer) || filters['customer_name'].present?
          scope = scope.includes(:customer)
        end

        scope
      end
      
      # Add qbo options to the aviable columns
      # Redmine builds its list first (custom fields, spent time); setting @available_columns before
      # calling super made Redmine return early and leave those columns out
      def available_columns
        return @available_columns if @available_columns

        columns = super
        columns << QueryColumn.new(:customer, sortable: "#{Issue.table_name}.customer_id", groupable: true, caption: :field_customer)
        columns
      end
      
      # Add customers to filters
      def initialize_available_filters
        #add_available_filter "customer_id", type: :list, name: l(:field_customer), :values => lambda {Customer.pluck(:name, :id).map {|name, id| [name, id.to_s]}}
        add_available_filter( 'customer_name', type: :text, name: l(:field_customer))
        super
      end

      def sql_for_customer_name_field(field, operator, value)
        pattern = "%#{value.first}%"

        sql = case operator
              when '~'
                "#{Customer.table_name}.name LIKE ?"
              when '!~'
                "#{Customer.table_name}.name NOT LIKE ?"
              else
                return nil
              end

        Issue.joins(:customer).sanitize_sql_for_conditions([sql, pattern])
      end
    end
  end
end
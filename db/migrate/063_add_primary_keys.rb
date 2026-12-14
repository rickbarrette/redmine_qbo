#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.


# Gives the plugin's tables the primary keys they were always meant to have (see 050): the QuickBooks id on
# customers, employees, estimates and invoices, and both ids on invoices_issues. The models already treat id
# as the primary key, so nothing changes for them. Databases that require a primary key on every table
# (e.g. DigitalOcean's managed MySQL) need them, and replication does too.
#
# Rows that can't have a key are deleted first: they can't be found, synced or linked to. In older data,
# invoices without an id (a failed save leaves only a number), and invoices_issues rows without an invoice
# (019/021 copied every issue's invoice column, empty ones too).
class AddPrimaryKeys < ActiveRecord::Migration[7.0]
  KEYS = {
    customers: %w[id],
    employees: %w[id],
    estimates: %w[id],
    invoices: %w[id],
    invoices_issues: %w[issue_id invoice_id]
  }.freeze

  def up
    # SQLite can't add a primary key to a table; it doesn't need one
    return if connection.adapter_name.to_s.downcase.include?('sqlite')

    KEYS.each do |table, columns|
      next unless table_exists?(table)
      next if connection.primary_keys(table).any?

      db = connection
      quoted = db.quote_table_name(table)
      key = columns.map { |c| db.quote_column_name(c) }.join(', ')
      blank = columns.map { |c| "#{db.quote_column_name(c)} IS NULL" }.join(' OR ')
      removed = db.delete("DELETE FROM #{quoted} WHERE #{blank}")
      say "#{table}: removed #{removed} rows without #{columns.join(' or ')}" if removed.positive?

      duplicated = db.select_value("SELECT COUNT(*) FROM (SELECT 1 FROM #{quoted} GROUP BY #{key} HAVING COUNT(*) > 1) d").to_i
      raise "#{table} has #{duplicated} duplicated keys; can't add its primary key" if duplicated.positive?

      execute "ALTER TABLE #{quoted} ADD PRIMARY KEY (#{key})"
    end
  end

  # The keys go; the deleted rows don't come back
  def down
    return if connection.adapter_name.to_s.downcase.include?('sqlite')

    KEYS.each_key do |table|
      next unless table_exists?(table) && connection.primary_keys(table).any?

      if connection.adapter_name.to_s.downcase.include?('mysql') || connection.adapter_name.to_s.downcase.include?('trilogy')
        execute "ALTER TABLE #{connection.quote_table_name(table)} DROP PRIMARY KEY"
      else
        execute "ALTER TABLE #{connection.quote_table_name(table)} DROP CONSTRAINT #{connection.quote_column_name("#{table}_pkey")}"
      end
    end
  end
end

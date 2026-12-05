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

# UserEmployeeJob and the user callbacks that queue it: a new user gets a QuickBooks employee, and locking or
# unlocking the user makes that employee inactive or active. (Jobs run inline in Redmine's test environment.)
class UserEmployeeTest < ActiveSupport::TestCase
  include QboFakeServiceHelper
  fixtures :users, :email_addresses

  def setup
    Employee.where(id: [31, 32]).delete_all
    @fake = install_fake_quickbooks
    RedmineQbo.stubs(:employee_user_sync?).returns(true)
  end

  def remote_employee(id, name, active: true)
    Quickbooks::Model::Employee.new(id: id.to_s, display_name: name, active: active, sync_token: 0)
  end

  def new_user(attrs = {})
    user = User.new({ firstname: 'Pat', lastname: 'Tester', mail: 'pat.tester@example.net' }.merge(attrs))
    user.login = 'pat.tester'
    user.password = user.password_confirmation = 'secret-password-1'
    user
  end

  def test_a_new_user_gets_a_new_employee
    user = new_user
    user.save!

    created = @fake.created.last
    assert_kind_of Quickbooks::Model::Employee, created
    assert_equal ['Pat', 'Tester', 'Pat Tester', 'pat.tester@example.net', true],
                 [created.given_name, created.family_name, created.display_name, created.primary_email_address.address, created.active?]
    assert_equal created.id.to_i, user.reload.employee_id
    assert_equal ['Pat Tester', true], Employee.find(created.id).values_at(:name, :active)
  end

  def test_a_new_user_is_linked_to_the_employee_with_its_name
    @fake.add(remote_employee(31, 'Pat Tester'))
    @fake.query_results["DisplayName = 'Pat Tester'"] = [@fake.records['31']]
    user = new_user
    user.save!

    assert_empty @fake.created
    assert_equal 31, user.reload.employee_id
  end

  def test_an_inactive_employee_with_its_name_is_made_active_again
    @fake.add(remote_employee(31, 'Pat Tester', active: false))
    Employee.create!(id: 31, name: 'Pat Tester', active: false, skip_qbo_push: true)
    user = new_user
    user.save!

    assert_empty @fake.created
    assert @fake.records['31'].active?
    assert_equal 31, user.reload.employee_id
    assert Employee.find(31).active
  end

  def test_names_are_quoted_in_the_query
    user = new_user(lastname: "O'Brien")
    user.save!
    assert(@fake.queries.any? { |sql| sql.include?("DisplayName = 'Pat O\\'Brien'") })
  end

  def test_a_name_a_customer_already_has_gets_an_employee_name
    @fake.taken_names = ['Pat Tester']
    user = new_user
    user.save!

    created = @fake.created.last
    assert_equal ['Pat Tester (Employee)', 'Pat', 'Tester'], [created.display_name, created.given_name, created.family_name]
    assert_equal created.id.to_i, user.reload.employee_id
  end

  def test_an_employee_with_the_employee_name_is_linked_and_kept
    @fake.add(remote_employee(31, 'Pat Tester (Employee)'))
    @fake.records['31'].given_name = 'Pat'
    @fake.records['31'].family_name = 'Tester'
    @fake.query_results["DisplayName = 'Pat Tester (Employee)'"] = [@fake.records['31']]
    user = new_user
    user.save!
    assert_empty @fake.created
    assert_equal 31, user.reload.employee_id

    UserEmployeeJob.perform_now(user.id, 'check')
    assert_equal 31, user.reload.employee_id
    assert_empty @fake.created
  end

  def test_an_address_quickbooks_would_refuse_is_left_off
    RedmineQbo.stubs(:employee_user_sync?).returns(false)
    user = new_user
    user.save!
    user.email_address.update_column(:address, 'pat@localhost')
    RedmineQbo.stubs(:employee_user_sync?).returns(true)
    UserEmployeeJob.perform_now(user.reload.id, 'link')

    created = @fake.created.last
    assert_nil created.primary_email_address
    assert_equal created.id.to_i, user.reload.employee_id
  end

  def test_a_user_given_an_employee_or_not_active_gets_none
    @fake.add(remote_employee(32, 'Someone Else'))
    Employee.create!(id: 32, name: 'Someone Else', skip_qbo_push: true)
    new_user(employee_id: 32).save!
    new_user(status: User::STATUS_REGISTERED, mail: 'pat.registered@example.net').tap { |u| u.login = 'pat.registered' }.save!
    assert_empty @fake.created
  end

  def test_activating_a_registered_user_gives_it_an_employee
    user = new_user(status: User::STATUS_REGISTERED)
    user.save!
    assert_empty @fake.created

    user.activate!
    assert_equal @fake.created.last.id.to_i, user.reload.employee_id
  end

  def test_locking_and_unlocking_a_user_follows_its_employee
    @fake.add(remote_employee(31, 'John Smith'))
    Employee.create!(id: 31, name: 'John Smith', skip_qbo_push: true)
    user = User.find(2)
    user.update_column(:employee_id, 31)

    user.lock!
    assert_not @fake.records['31'].active?
    assert_not Employee.find(31).active
    assert_equal 31, user.reload.employee_id

    user.activate!
    assert @fake.records['31'].active?
    assert Employee.find(31).active
    assert_empty @fake.created
  end

  def test_unlocking_a_user_without_an_employee_makes_none
    user = User.find(2)
    user.update_column(:employee_id, nil)
    user.lock!
    user.activate!
    assert_empty @fake.created
    assert_empty @fake.updated
  end

  def test_nothing_happens_with_the_setting_off
    RedmineQbo.stubs(:employee_user_sync?).returns(false)
    new_user.save!
    user = User.find(2)
    user.update_column(:employee_id, 31)
    user.lock!
    assert_empty @fake.created
    assert_empty @fake.updated
  end

  def test_other_changes_to_a_user_do_nothing
    user = User.find(2)
    user.update_column(:employee_id, nil)
    user.update!(firstname: 'Johnny')
    assert_empty @fake.created
  end

  def test_the_user_form_offers_active_employees_and_the_users_own
    Employee.create!(id: 31, name: 'Locked Tech', active: false, skip_qbo_push: true)
    Employee.create!(id: 32, name: 'Active Tech', skip_qbo_push: true)
    user = User.find(2)
    user.employee_id = 31
    form = Struct.new(:options) { def select(_field, options, **) = (self.options = options) }.new

    RedmineQbo::Hooks::UsersShowHookListener.instance.view_users_form(user: user, form: form)
    assert_includes form.options, ['Locked Tech', 31]
    assert_includes form.options, ['Active Tech', 32]

    user.employee_id = nil
    RedmineQbo::Hooks::UsersShowHookListener.instance.view_users_form(user: user, form: form)
    assert_not_includes form.options.map(&:last), 31
  end

  def test_check_all_queues_a_check_for_active_users_and_locked_users_with_an_employee
    User.where(type: 'User').update_all(employee_id: nil)
    User.find(5).update_columns(status: User::STATUS_LOCKED, employee_id: 31)
    User.find(2).update_column(:employee_id, 32)
    User.find(8).update_columns(status: User::STATUS_LOCKED) if User.exists?(8)
    active_without = User.active.where(employee_id: nil).pluck(:id)

    adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test
    begin
      counts = UserEmployeeJob.check_all
      enqueued = ActiveJob::Base.queue_adapter.enqueued_jobs
    ensure
      ActiveJob::Base.queue_adapter = adapter
    end
    jobs = enqueued.map { |job| job['arguments'] }

    assert_equal({ link: active_without.size, verify: 2 }, counts)
    assert_equal (active_without + [2, 5]).sort, jobs.map(&:first).sort
    assert_equal ['check'], jobs.map(&:last).uniq
    # Spread out so QuickBooks doesn't throttle them
    times = enqueued.map { |job| Time.iso8601(job['scheduled_at']) }.sort
    assert times.each_cons(2).all? { |a, b| b - a >= UserEmployeeJob::CHECK_SPACING - 0.5 }
  end

  # User 2 is John Smith, user 3 Dave Lopper (fixtures)
  def run_check(user_id)
    UserEmployeeJob.perform_now(user_id, 'check')
    User.find(user_id)
  end

  def test_check_keeps_a_correct_employee
    @fake.add(remote_employee(31, 'john smith'))
    User.find(2).update_column(:employee_id, 31)
    assert_equal 31, run_check(2).employee_id
    assert_empty @fake.created
  end

  def test_check_accepts_the_given_and_family_names
    @fake.add(remote_employee(31, 'Smith, John').tap { |e| e.given_name = 'John'; e.family_name = 'Smith' })
    User.find(2).update_column(:employee_id, 31)
    assert_equal 31, run_check(2).employee_id
  end

  def test_check_relinks_a_user_given_someone_elses_employee
    @fake.add(remote_employee(31, 'Dave Lopper'))
    @fake.add(remote_employee(32, 'John Smith'))
    Employee.create!(id: 32, name: 'John Smith', skip_qbo_push: true)
    User.find(2).update_column(:employee_id, 31)

    assert_equal 32, run_check(2).employee_id
    assert @fake.records['31'].active?, "Dave's employee is left alone"
    assert_empty @fake.created
  end

  def test_check_makes_a_new_employee_when_the_linked_one_is_gone_or_wrong
    User.find(2).update_column(:employee_id, 99)
    user = run_check(2)
    assert_equal ['John Smith'], @fake.created.map(&:display_name)
    assert_equal @fake.created.first.id.to_i, user.employee_id
  end

  def test_check_of_a_locked_user_with_a_wrong_employee
    @fake.add(remote_employee(31, 'Dave Lopper'))
    User.find(2).update_columns(status: User::STATUS_LOCKED, employee_id: 31)
    assert_nil run_check(2).employee_id, 'no employee of its own: the link is cleared, none is made'
    assert @fake.records['31'].active?
    assert_empty @fake.created

    @fake.add(remote_employee(32, 'John Smith'))
    @fake.query_results["DisplayName = 'John Smith'"] = [@fake.records['32']]
    User.find(2).update_column(:employee_id, 31)
    assert_equal 32, run_check(2).employee_id
    assert_not @fake.records['32'].active?, 'its own employee is linked and made inactive'
  end

  def test_check_follows_the_users_status
    @fake.add(remote_employee(31, 'John Smith', active: false))
    User.find(2).update_column(:employee_id, 31)
    run_check(2)
    assert @fake.records['31'].active?

    User.find(2).update_column(:status, User::STATUS_LOCKED)
    run_check(2)
    assert_not @fake.records['31'].active?
  end

  def test_locking_leaves_an_employee_another_active_user_still_has
    @fake.add(remote_employee(31, 'John Smith'))
    User.where(id: [2, 3]).update_all(employee_id: 31)
    User.find(3).lock!
    assert @fake.records['31'].active?
  end

  def test_check_all_makes_employees_for_users_not_in_quickbooks_and_links_the_rest
    User.where(type: 'User').update_all(employee_id: nil)
    User.where.not(id: [2, 3]).where(type: 'User').update_all(status: User::STATUS_LOCKED)
    @fake.add(remote_employee(31, 'John Smith'))
    @fake.query_results["DisplayName = 'John Smith'"] = [@fake.records['31']]

    adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test
    begin
      UserEmployeeJob.check_all
      jobs = ActiveJob::Base.queue_adapter.enqueued_jobs.map { |job| job['arguments'] }
    ensure
      ActiveJob::Base.queue_adapter = adapter
    end
    jobs.each { |args| UserEmployeeJob.perform_now(*args) }

    assert_equal 31, User.find(2).employee_id
    assert_equal ['Dave Lopper'], @fake.created.map(&:display_name)
    assert_equal @fake.created.first.id.to_i, User.find(3).employee_id
  end
end

#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

#authentication
get 'qbo/authenticate', to: 'qbo#authenticate'
get 'qbo/oauth_callback', to: 'qbo#oauth_callback'

#manual sync (POST: a link or an image on another page can't start one)
post 'qbo/sync', to: 'qbo#sync'
# one type from the settings page's Synchronization table, e.g. a companion plugin's (see QboBaseModel.qbo_sync)
post 'qbo/sync/:entity', to: 'qbo#sync_entity', as: :qbo_sync_entity, constraints: { entity: /[A-Z][A-Za-z0-9]*/ }
post 'invoices/sync', to: 'invoices#sync'
post 'estimates/sync', to: 'estimates#sync'
post 'employees/sync', to: 'employees#sync'
post 'employees/check_users', to: 'employees#check_users', as: :employees_check_users

#webhook
post 'qbo/webhook', to: 'qbo#webhook'

# Estimate & Invoice PDF
# The search (by number) comes first, or estimates/:id would take "doc" as the id
get 'estimates/doc/', to: 'estimates#doc', as: :estimate_doc
get 'estimates/:id', to: 'estimates#show', as: :estimate
# An invoice for whoever opens it: the editor, or the PDF for those who can't write invoices (invoices/doc?id=)
get 'invoices/doc', to: 'invoices#doc', as: :invoice_doc
get 'invoices/:id', to: 'invoices#show', as: :invoice

#manual billing
post 'bill/:id', to: 'qbo#bill', as: :bill

#customer issue view
get 'customers/view/:token', to: 'customers#view', as: :view
post 'customers/share/:id', to: 'customers#share', as: :share

resources :customers, except: [:destroy] do
  collection do
    get :autocomplete
    post :sync
  end
end

# Estimate writer pages. Kept under /qbo_estimates so they don't clash with redmine_qbo's /estimates/:id PDF route.
resources :qbo_estimates, only: [:new, :create, :edit, :update] do
  member do
    post :send_email
    patch :update_status
    patch :update_follow_up
    patch :source_notes
    patch :part_status
    post :add_journal
    get :parts_sheet
    get :issues_preview
    post :create_issues
  end
  collection do
    get :customer_info
    get :items
    get :on_order
    post :refresh_company
  end
end

# Invoice writer pages (redmine_qbo has /invoices/:id for the PDF)
resources :qbo_invoices, only: [:new, :create, :edit, :update] do
  member do
    post :send_email
    post :void
  end
  collection do
    get :import_options
  end
end

# Estimate and invoice drafts, kept in Redmine until they're saved to QuickBooks (continued on the editors)
resources :qbo_drafts, only: [:index, :destroy]
# Named estimate templates for common jobs (saved and inserted on the estimate editor)
resources :qbo_estimate_templates, only: [:index, :show, :create, :edit, :update, :destroy]

# Customer refunds (SOP-OPS-014): /qbo_refunds/new?customer_id=
resources :qbo_refunds, only: [:new, :create, :show] do
  member do
    get :pdf
    post :email
  end
  collection do
    get :new_invoice
    post :create_invoice
  end
end

# Receive payment pages, and a customer's payments (/qbo_payments?customer_id=)
resources :qbo_payments, only: [:index, :new, :create, :show, :edit, :update] do
  member do
    get :pdf
  end
  collection do
    post :sync
    get :open_invoices
  end
end

# QuickBooks product/service list (moved from redmine_qbo_lineitems; same URLs)
resources :items do
  collection do
    get :autocomplete
    post :sync
  end
end

# QuickBooks income accounts
resources :accounts, only: [:index] do
  collection do
    patch :set_default
    post :sync
  end
end

# Business report (estimates, invoices, payments and hours for a period)
get 'qbo_reports', to: 'qbo_reports#index', as: :qbo_reports

# The staff guide (doc/*.md) in a project's wiki, for pages no wiki page shows with {{qbo_doc}}
get 'projects/:project_id/guide', to: 'qbo_docs#index', as: :project_qbo_docs
get 'projects/:project_id/guide/:source/:page', to: 'qbo_docs#show', as: :project_qbo_doc,
    constraints: { source: /[a-z0-9][a-z0-9_-]*/, page: /[a-z0-9][a-z0-9_-]*/ }

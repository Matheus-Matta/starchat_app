namespace :catalog do
  desc 'Fill the CPF/CNPJ of contacts and orders that came without one, in background jobs. ' \
       'Usage: rake catalog:backfill_documents[ACCOUNT_ID] (every account with the catalog when omitted)'
  task :backfill_documents, [:account_id] => :environment do |_task, args|
    accounts = args[:account_id] ? Account.where(id: args[:account_id]) : Account.all.select { |account| account.feature_enabled?('catalog') }
    accounts.each do |account|
      Catalog::DocumentBackfillJob.perform_later(account)
      puts "Queued the document backfill for account #{account.id}"
    end
  end
end

# Coming-soon models no longer pass account validation, so drop any saved overrides
# that point at one; otherwise every later save of those accounts would fail.
class RemoveComingSoonCosmosModelOverrides < ActiveRecord::Migration[7.1]
  def up
    coming_soon = Llm::Models.models.select { |_id, config| config['coming_soon'] }.keys

    # jsonb_typeof skips accounts whose overrides were cleared to a JSON null.
    Account.where("jsonb_typeof(settings -> 'cosmos_models') = 'object'").find_each do |account|
      models = account.settings['cosmos_models']
      kept = models.reject { |_feature, model| coming_soon.include?(model) }
      next if kept.size == models.size

      account.update_columns(settings: account.settings.merge('cosmos_models' => kept))
    end
  end

  def down; end
end

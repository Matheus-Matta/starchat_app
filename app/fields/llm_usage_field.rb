require 'administrate/field/base'

class LlmUsageField < Administrate::Field::Base
  def months
    [Time.current, 1.month.ago].map do |time|
      { label: I18n.l(time.to_date, format: '%B %Y'), rows: rows_for(time.all_month) }
    end
  end

  private

  def rows_for(period)
    data.where(created_at: period)
        .group(:credential_source, :model)
        .order(:credential_source, :model)
        .pluck(:credential_source, :model, Arel.sql('COUNT(*)'), Arel.sql('SUM(input_tokens)'),
               Arel.sql('SUM(output_tokens)'), Arel.sql('SUM(cached_tokens)'))
        .map do |source, model, calls, input_tokens, output_tokens, cached_tokens|
          { source: I18n.t("super_admin.llm_usage.sources.#{source}"), model: model, calls: calls,
            input_tokens: input_tokens, output_tokens: output_tokens, cached_tokens: cached_tokens }
        end
  end
end

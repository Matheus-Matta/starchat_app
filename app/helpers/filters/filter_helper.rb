module Filters::FilterHelper
  def build_condition_query(model_filters, query_hash, current_index)
    current_filter = model_filters[query_hash['attribute_key']]

    # Throw InvalidOperator Error if the attribute is a standard attribute
    # and the operator is not allowed in the config
    if current_filter.present? && current_filter['filter_operators'].exclude?(query_hash[:filter_operator])
      raise CustomExceptions::CustomFilter::InvalidOperator.new(
        attribute_name: query_hash['attribute_key'],
        allowed_keys: current_filter['filter_operators']
      )
    end

    # Every other filter expects a value to be present
    raise CustomExceptions::CustomFilter::InvalidValue.new(attribute_name: query_hash['attribute_key']) if %w[is_present is_not_present].exclude?(query_hash[:filter_operator]) && query_hash['values'].blank?

    condition_query = build_condition_query_string(current_filter, query_hash, current_index)
    # The query becomes empty only when it doesn't match to any supported
    # standard attribute or custom attribute defined in the account.
    if condition_query.empty?
      raise CustomExceptions::CustomFilter::InvalidAttribute.new(key: query_hash['attribute_key'],
                                                                 allowed_keys: model_filters.keys)
    end

    condition_query
  end

  def build_condition_query_string(current_filter, query_hash, current_index)
    return handle_nil_filter(query_hash, current_index) if current_filter.nil?

    filter_operator_value = filter_operation(query_hash, current_index)

    case current_filter['attribute_type']
    when 'additional_attributes'
      handle_additional_attributes(query_hash, filter_operator_value, current_filter['data_type'])
    else
      handle_standard_attributes(current_filter, query_hash, current_index, filter_operator_value)
    end
  end

  def handle_nil_filter(query_hash, current_index)
    attribute_type = "#{filter_config[:entity].downcase}_attribute"
    custom_attribute_query(query_hash, attribute_type, current_index)
  end

  def handle_additional_attributes(query_hash, filter_operator_value, data_type)
    if data_type == 'text_case_insensitive'
      ActiveRecord::Base.sanitize_sql_array(
        ["LOWER(#{filter_config[:table_name]}.additional_attributes ->> ?) #{filter_operator_value} #{query_hash[:query_operator]}",
         query_hash[:attribute_key]]
      )
    else
      ActiveRecord::Base.sanitize_sql_array(
        ["#{filter_config[:table_name]}.additional_attributes ->> ? #{filter_operator_value} #{query_hash[:query_operator]} ",
         query_hash[:attribute_key]]
      )
    end
  end

  def handle_standard_attributes(current_filter, query_hash, current_index, filter_operator_value)
    # Para contatos, inbox_id é uma relação many-to-many através de contact_inboxes
    return contact_inbox_filter_query(query_hash, current_index) if query_hash[:attribute_key] == 'inbox_id' && filter_config[:entity] == 'Contact'

    case current_filter['data_type']
    when 'date'
      date_filter(current_filter, query_hash, filter_operator_value)
    when 'labels'
      tag_filter_query(query_hash, current_index)
    when 'text_case_insensitive'
      text_case_insensitive_filter(query_hash, filter_operator_value)
    else
      return text_cast_filter(query_hash, filter_operator_value) if text_search_on_display_id?(query_hash)

      default_filter(query_hash, filter_operator_value)
    end
  end

  def date_filter(current_filter, query_hash, filter_operator_value)
    "(#{filter_config[:table_name]}.#{query_hash[:attribute_key]})::#{current_filter['data_type']} " \
      "#{filter_operator_value} #{query_hash[:query_operator]}"
  end

  def text_case_insensitive_filter(query_hash, filter_operator_value)
    "LOWER(#{filter_config[:table_name]}.#{query_hash[:attribute_key]}) " \
      "#{filter_operator_value} #{query_hash[:query_operator]}"
  end

  def text_cast_filter(query_hash, filter_operator_value)
    "(#{filter_config[:table_name]}.#{query_hash[:attribute_key]})::text #{filter_operator_value} #{query_hash[:query_operator]}"
  end

  def default_filter(query_hash, filter_operator_value)
    return assignee_presence_filter(filter_config[:table_name], query_hash) if query_hash[:attribute_key] == 'assignee_id' && query_hash[:filter_operator].in?(%w[is_present is_not_present])

    "#{filter_config[:table_name]}.#{query_hash[:attribute_key]} #{filter_operator_value} #{query_hash[:query_operator]}"
  end

  # Assignee ownership can live in either column until it is standardized as a polymorphic association.
  def assignee_presence_filter(table_name, query_hash)
    return "(#{table_name}.assignee_id IS NOT NULL OR #{table_name}.assignee_agent_bot_id IS NOT NULL) #{query_hash[:query_operator]}" if query_hash[:filter_operator] == 'is_present'

    "(#{table_name}.assignee_id IS NULL AND #{table_name}.assignee_agent_bot_id IS NULL) #{query_hash[:query_operator]}"
  end

  def text_search_on_display_id?(query_hash)
    query_hash[:attribute_key] == 'display_id' && %w[contains does_not_contain].include?(query_hash[:filter_operator])
  end

  def validate_single_condition(condition)
    values = Array.wrap(condition['values'])
    raise CustomExceptions::CustomFilter::InvalidValue.new(attribute_name: condition['attribute_key']) if values.any? { |v| v.respond_to?(:to_h) }

    return if condition['query_operator'].to_s.empty?

    raise CustomExceptions::CustomFilter::InvalidQueryOperator.new({}) unless %w[AND OR].include?(condition['query_operator'].to_s.upcase)
  end

  def conversation_status_values(values)
    return Conversation.statuses.values if values.include?('all')

    values.map { |x| Conversation.statuses[x.to_sym] }
  end

  def conversation_priority_values(values)
    values.map { |x| Conversation.priorities[x.to_sym] }
  end

  def message_type_values(values)
    values.map { |x| Message.message_types[x.to_sym] }
  end

  def contact_inbox_filter_query(query_hash, current_index)
    query_operator = query_hash[:query_operator]
    # rubocop:disable Rails/HelperInstanceVariable
    @filter_values["value_#{current_index}"] = filter_values(query_hash)
    # rubocop:enable Rails/HelperInstanceVariable

    contact_inbox_relation_query = 'SELECT * FROM contact_inboxes WHERE contact_inboxes.contact_id = contacts.id'
    inbox_query = "AND contact_inboxes.inbox_id IN (:value_#{current_index})"

    case query_hash[:filter_operator]
    when 'equal_to'
      "EXISTS (#{contact_inbox_relation_query} #{inbox_query}) #{query_operator}"
    when 'not_equal_to'
      "NOT EXISTS (#{contact_inbox_relation_query} #{inbox_query}) #{query_operator}"
    when 'is_present'
      "EXISTS (#{contact_inbox_relation_query}) #{query_operator}"
    when 'is_not_present'
      "NOT EXISTS (#{contact_inbox_relation_query}) #{query_operator}"
    end
  end
end

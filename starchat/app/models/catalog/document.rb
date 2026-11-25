# CPF and CNPJ: kept as digits, valid only with the right check digits.
module Catalog::Document
  CPF_LENGTH = 11
  CNPJ_LENGTH = 14
  CPF_WEIGHTS = [(2..10).to_a.reverse, (2..11).to_a.reverse].freeze
  CNPJ_WEIGHTS = [[5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2], [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2]].freeze

  module_function

  def normalize(value)
    value.to_s.gsub(/\D/, '').presence
  end

  def valid?(value)
    digits = normalize(value)
    return false if digits.nil? || digits.chars.uniq.one?

    case digits.length
    when CPF_LENGTH then check_digits?(digits, CPF_WEIGHTS)
    when CNPJ_LENGTH then check_digits?(digits, CNPJ_WEIGHTS)
    else false
    end
  end

  # 'individual' for a CPF, 'company' for a CNPJ.
  def person_type(value)
    normalize(value)&.length == CNPJ_LENGTH ? 'company' : 'individual'
  end

  def format(value)
    digits = normalize(value).to_s
    case digits.length
    when CPF_LENGTH then digits.sub(/\A(\d{3})(\d{3})(\d{3})(\d{2})\z/, '\1.\2.\3-\4')
    when CNPJ_LENGTH then digits.sub(/\A(\d{2})(\d{3})(\d{3})(\d{4})(\d{2})\z/, '\1.\2.\3/\4-\5')
    else digits
    end
  end

  def check_digits?(digits, weights)
    numbers = digits.chars.map(&:to_i)
    weights.each_with_index.all? do |weight, index|
      position = numbers.length - 2 + index
      remainder = numbers.first(position).zip(weight).sum { |number, factor| number * factor } % 11
      numbers[position] == (remainder < 2 ? 0 : 11 - remainder)
    end
  end
end

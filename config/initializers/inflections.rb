# frozen_string_literal: true

ActiveSupport::Inflector.inflections(:en) do |inflect|
  inflect.irregular "quota", "quotas"
  inflect.acronym "OAuth"
  inflect.acronym "SSO"
  inflect.acronym "ICP"
end


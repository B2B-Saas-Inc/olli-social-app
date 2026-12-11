# frozen_string_literal: true

module Goals
  # Small numbers in words, the way the app writes them ("three posts").
  module Words
    NUMBERS = %w[no one two three four five six seven eight nine ten].freeze

    module_function

    def number(count)
      NUMBERS[count] || count.to_fs(:delimited)
    end

    def count(count, noun)
      "#{number(count)} #{count == 1 ? noun : noun.pluralize}"
    end

    def short_date(time)
      time.strftime("%b %-d")
    end
  end
end

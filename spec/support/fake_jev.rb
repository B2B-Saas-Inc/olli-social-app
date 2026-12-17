# frozen_string_literal: true

# Answers every Jev question in a request without calling TypeSafe: Noul
# questions get +noul+ (by question id prefix, default 0.1, "shape" 0.9),
# Score questions get +score+ (by id, default 1.0). A value may be a proc of
# the request's state and the question's trailing index.
class FakeJev
  attr_reader :requests

  def initialize(noul: {}, score: {})
    @noul = { "shape" => 0.9 }.merge(noul)
    @score = score
    @requests = []
  end

  def ask(state:, questions:, **)
    @requests << { state: state, questions: questions }
    answers = questions.to_h { |question| [question.id, answer(question, state)] }
    Ai::Jev::Result.new(answers: answers, model: "jev-test", input_tokens: 100, cost_usd: BigDecimal("0.00001"))
  end

  private

  def answer(question, state)
    value = if question.type == "noul"
              @noul.fetch(question.id) { @noul.fetch(question.id.sub(/_\d+\z/, ""), 0.1) }
            else
              @score.fetch(question.id, 1.0)
            end
    value = value.call(state, question.id[/\d+\z/].to_i) if value.respond_to?(:call)
    Ai::Jev::Answer.new(id: question.id, type: question.type, value: value, confidence: 0.9, probabilities: {})
  end
end

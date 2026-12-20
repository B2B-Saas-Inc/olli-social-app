# frozen_string_literal: true

module Studio
  # Makes a template's image on the server and keeps it: ServerRender draws
  # the main design and each other standard shape with the values given, and
  # RenderSaver stores them in the Library as one stack (and opens a draft
  # when asked). For callers with no browser canvas: the draw endpoint, the
  # avatar's tool and the agents.
  class Draw
    def initialize(template:, user:)
      @template = template
      @user = user
    end

    # +values+ are fill-in values by field key; a field left out keeps the
    # template's sample content. Returns RenderSaver's Result. Raises
    # TemplateSchema::Invalid for a template that is not ready, and what
    # RenderSaver#save! raises.
    def call(values: {}, caption: nil, compose: false)
      raise TemplateSchema::Invalid, "This template is not ready yet." unless @template.ready?

      clean = TemplateSchema.normalize_values(@template.definition, values.to_h)
      files = ServerRender.new(template: @template).call(values: clean)
      RenderSaver.new(template: @template, user: @user).save!(files: files, values: clean, caption: caption, compose: compose)
    end
  end
end

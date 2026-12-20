# frozen_string_literal: true

module Studio
  # The background build of a template that does not come ready-made: reading
  # a screenshot, designing from a description, importing a Figma frame.
  module TemplateBuild
    JOBS = {
      "screenshot" => "StudioExtractTemplateJob",
      "prompt" => "StudioDesignTemplateJob",
      "figma" => "StudioFigmaImportJob"
    }.freeze

    module_function

    def buildable?(template)
      JOBS.key?(template.origin)
    end

    # Queues the build of an "extracting" template for +user+.
    def start(template, user)
      JOBS.fetch(template.origin).constantize.perform_later(template.id, user.id)
    end

    # Marks a built template ready and gives it a picture for the list. The
    # picture is a nicety: a template is ready without one.
    def finish!(template, **attributes)
      template.update!(status: "ready", failure_reason: nil, **attributes)
      add_thumbnail(template)
      template
    end

    def fail!(template, reason)
      template&.update!(status: "failed", failure_reason: reason.to_s.slice(0, 250))
    end

    def add_thumbnail(template)
      png = ServerRender.new(template: template).thumbnail
      template.thumbnail.attach(io: StringIO.new(png), filename: "thumbnail.png", content_type: "image/png")
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { studio_template_id: template.id, feature: "studio_thumbnail" })
    end
  end
end

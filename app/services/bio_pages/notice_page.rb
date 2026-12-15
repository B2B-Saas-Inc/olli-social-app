# frozen_string_literal: true

require "erb"

module BioPages
  # The small pages a visitor sees after sending the form: thanks, or what to fix.
  # Drawn in the page's own colours and fonts, with no script.
  class NoticePage
    include ERB::Util

    def initialize(page)
      @page = page
    end

    def thanks
      render("Thank you", @page.signup_form.text("thanks"))
    end

    def problem(errors)
      list = errors.map { |error| "<li>#{h(error)}</li>" }.join
      render("Check your details", "", extra: "<ul>#{list}</ul>")
    end

    def full
      render("This list is full", "This page isn't taking new sign-ups right now.")
    end

    private

    def render(title, message, extra: "")
      colors = @page.theme_colors
      fonts = @page.theme_font_sources
      body_font = Fonts.stack(fonts.dig("body", "family"), fonts.dig("body", "category"))
      heading_font = Fonts.stack(fonts.dig("heading", "family"), fonts.dig("heading", "category"))
      faces = Fonts.faces_css(@page.workspace, fonts)
      back = @page.url ? %(<p><a href="#{h(@page.url)}">Back to #{h(name)}</a></p>) : ""
      paragraph = message.present? ? "<p>#{h(message)}</p>" : ""
      <<~HTML
        <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="robots" content="noindex"><meta name="viewport" content="width=device-width, initial-scale=1"><title>#{h(title)}</title>
        <style>#{faces}body{margin:0;background:#{colors[:bg]};color:#{colors[:text]};font:16px/1.5 #{body_font}}main{max-width:30rem;margin:4rem auto;padding:0 1.25rem;text-align:center}h1{font-size:1.375rem;margin:0 0 .75rem;font-family:#{heading_font}}ul{text-align:left}a{color:#{colors[:text]}}</style></head>
        <body><main><h1>#{h(title)}</h1>#{paragraph}#{extra}#{back}</main></body></html>
      HTML
    end

    def name
      @page.display_name.presence || @page.handle
    end
  end
end

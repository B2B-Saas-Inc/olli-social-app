# frozen_string_literal: true

# Markup helpers for the transactional emails. Every email renders inside
# app/views/layouts/mailer.html.erb and builds its body from these, so type,
# colour and spacing change in one place. Colours are Olli Social's design
# tokens (violet fill, mauve text, neutral surfaces); the dark-mode values are
# the layout's media query.
module MailerHelper
  FONT = "Inter, -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif"
  INK = "#1b1b1b"
  TEXT = "#484554"
  MUTED = "#5f5b6c"
  BRAND = "#420ab2"
  BORDER = "#e4e0ec"
  PANEL = "#f9f9f9"

  # Mail clients cannot reach localhost, so the logo comes from the deployed web app.
  LOGO_HOST = "https://app.ollisocial.com"

  def mail_logo_url(scheme = :light)
    host = ENV["EMAIL_ASSET_HOST"].presence || LOGO_HOST
    "#{host}/email/olli-social-logo-#{scheme}.png"
  end

  # "LinkedIn", not "Linkedin".
  def mail_platform(post)
    Social::PostRules::NAMES.fetch(post.platform, post.platform.to_s.capitalize)
  end

  def mail_name(user)
    user.display_name.presence || user.email
  end

  def mail_date(date)
    date&.strftime("%B %-d, %Y")
  end

  # The one heading in an email. Also becomes the document <title>.
  def mail_heading(text)
    content_for(:title, text)
    tag.h1(
      text,
      class: "o-h1",
      style: "margin:0 0 20px;font-family:#{FONT};font-size:28px;line-height:34px;font-weight:600;letter-spacing:-0.02em;color:#{INK};"
    )
  end

  def mail_paragraph(text = nil, &)
    tag.p(
      text || capture(&),
      class: "o-text",
      style: "margin:0 0 16px;font-family:#{FONT};font-size:16px;line-height:24px;color:#{TEXT};"
    )
  end

  def mail_small(text = nil, &)
    tag.p(
      text || capture(&),
      class: "o-muted",
      style: "margin:0 0 12px;font-family:#{FONT};font-size:14px;line-height:21px;color:#{MUTED};"
    )
  end

  def mail_strong(text)
    tag.strong(text, class: "o-strong", style: "font-weight:600;color:#{INK};")
  end

  def mail_link(text, url)
    link_to(text, url, class: "o-link", style: "color:#{BRAND};text-decoration:underline;word-break:break-all;")
  end

  # Labelled facts, such as a post's platform or a sales inquiry's company.
  # Rows with a blank value are left out.
  def mail_details(rows)
    rows = rows.select { |pair| pair.last.present? }
    render("shared/mailer/details", rows: rows)
  end
end

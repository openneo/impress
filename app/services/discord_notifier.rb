require "net/http"

# Sends notifications to Discord via incoming webhooks. Used to alert when our
# Neologin cookie stops working, so the right people can rotate it, and when
# we find a brand-new color (in the Rainbow Pool, or on a Pet Style), so
# someone can check its settings.
#
# The webhook URL is read from NEOLOGIN_DISCORD_WEBHOOK_URL. If unset, we log
# the would-be notification and move on — useful in dev/test, and avoids
# blocking the rake task on a misconfigured webhook in production.
module DiscordNotifier
  WEBHOOK_ENV_VAR = "NEOLOGIN_DISCORD_WEBHOOK_URL"

  def self.notify_neologin_refreshed(cookie)
    who = cookie.created_by&.name || "someone"
    content = "✅ **Neologin cookie refreshed** by #{who} — import tasks are back online."
    post(content:)
  end

  def self.notify_neologin_failure(cookie, message:)
    age = ApplicationController.helpers.time_ago_in_words(cookie.created_at)
    content =
      "🚨 **Neologin cookie failed!** The current cookie (saved #{age} ago) " \
      "isn't working. Please rotate it at <#{admin_url}>.\n" \
      "```\n#{message.to_s.truncate(500)}\n```"

    post(content:)
  end

  def self.notify_new_colors(colors)
    names = colors.map { |c| "**#{c.human_name}** (##{c.id})" }.to_sentence
    content =
      "🎨 **New #{"color".pluralize(colors.size)}** found in the Rainbow " \
      "Pool: #{names}! Please double-check #{colors.size == 1 ? "its name" :
      "their names"} (the Rainbow Pool calls Elderlygirl \"ElderlyGir\", " \
      "so it's not always right), and our guess of " \
      "`basic: false, standard: false`."
    post(content:)
  end

  def self.notify_placeholder_color(color)
    content =
      "🎨 **New color** found on a Pet Style: **#{color.human_name}** " \
      "(##{color.id})! Neopets doesn't tell us its name there, so that's a " \
      "placeholder: please give it a real name, and double-check our guess " \
      "of `basic: false, standard: false`. (If the Rainbow Pool ever lists " \
      "it, its import will fill in the name for us.)"
    post(content:)
  end

  def self.post(content:)
    url = ENV[WEBHOOK_ENV_VAR]
    if url.blank?
      Rails.logger.warn(
        "[DiscordNotifier] #{WEBHOOK_ENV_VAR} not set; would have sent: #{content}"
      )
      return
    end

    # Keep timeouts short: we sometimes notify from inside a user's request
    # (e.g. modeling a pet whose style has a new color), and Net::HTTP's
    # defaults are a minute each.
    uri = URI.parse(url)
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
        open_timeout: 5, read_timeout: 5, write_timeout: 5) do |http|
      http.post(uri.request_uri, { content: }.to_json,
        "Content-Type" => "application/json")
    end
    unless response.is_a?(Net::HTTPSuccess)
      Rails.logger.error(
        "[DiscordNotifier] webhook POST failed: #{response.code} #{response.body}"
      )
    end
  rescue => e
    # A broken webhook should never break the caller — we already have Sentry
    # for the underlying failure that triggered the notification.
    Rails.logger.error("[DiscordNotifier] error posting webhook: #{e.message}")
    Sentry.capture_exception(e) if defined?(Sentry)
  else
    Rails.logger.info("[DiscordNotifier] Posted message: #{content}")
  end

  def self.admin_url
    Rails.application.routes.url_helpers.admin_neologin_cookies_url(
      host: Rails.application.config.action_mailer.default_url_options&.dig(:host) || "impress.openneo.net",
      protocol: "https",
    )
  rescue
    "https://impress.openneo.net/admin/neologin"
  end
end

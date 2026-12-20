# Models Pet Styles we don't have yet, from the Styling Studio's listing.
#
# Until now, we only learned about a style when someone loaded a pet wearing
# it. But the Styling Studio lists the styles it sells with a preview image of
# a pet wearing each one, and that image's hash is a "sci": Neopets' CustomPets
# API accepts it in place of a pet name ("@abc123"), and hands back the same
# data it does for a real pet, including the style's ID, color, body, and
# layers. (The Rainbow Pool import models new pet types the same way.)
#
# Then the Styling Studio import can fill in the new styles' names and
# thumbnails in the same run.
class AltStyle::StylingStudioModeling
  # This runs every 10 minutes, so we don't need to catch up all at once, and
  # we'd rather not send Neopets a burst of requests when a batch of styles
  # drops.
  MAX_TO_MODEL_PER_RUN = 20

  # When a style fails to model, wait this long before trying it again, so one
  # broken entry doesn't cost a request (and a Sentry event) every run. This is
  # best-effort: it relies on `Rails.cache` persisting between runs.
  RETRY_FAILURES_AFTER = 1.day

  SENTRY_TAGS = { task: "neopets:import:styling_studio" }.freeze

  # `styles` is a list of styles as from `Neopets::NCMall.load_styles`, with
  # `oii`, `name`, and `preview_image_hash` (which may be missing).
  def initialize(styles, max_to_model: MAX_TO_MODEL_PER_RUN,
      log: ->(message) { puts message })
    @styles = styles
    @max_to_model = max_to_model
    @log = log
  end

  # Returns the styles we modeled.
  def run!
    known_ids = AltStyle.where(id: @styles.map { |s| s[:oii] }).pluck(:id).to_set
    missing = @styles.
      reject { |s| known_ids.include?(s[:oii]) }.
      select { |s| s[:preview_image_hash].present? }.
      uniq { |s| s[:oii] }
    return [] if missing.empty?
    @log.call "Found #{missing.size} styles we don't have yet"

    # Skip ones that failed recently. And shuffle the rest, so that if some
    # fail every time, they can't crowd out the others under our limit.
    missing = missing.reject { |s| Rails.cache.exist?(failure_cache_key(s)) }
    missing = missing.shuffle
    if missing.size > @max_to_model
      @log.call "Modeling #{@max_to_model} of the #{missing.size} we can try " +
        "right now, which is our limit per run; the rest will wait"
    end

    modeled = []
    missing.first(@max_to_model).each do |style|
      alt_style = model_style(style)
      modeled << alt_style if alt_style
    rescue Pet::ModelingDisabled
      @log.call "Modeling is disabled, so skipping new styles"
      break
    end
    modeled
  end

  private

  def model_style(style)
    label = "#{style[:name]} (#{style[:oii]}, @#{style[:preview_image_hash]})"
    @log.call "Modeling new style: #{label}"

    # A preview isn't a real pet, and all we want from it is the style. So,
    # unlike loading a pet, we don't touch its base pet type, or save a Pet
    # record for it. That matters, because we often don't have the base pet
    # type yet (e.g. for colors no one actually paints their pets), and we
    # can't create it from here: the only body ID in the data is the style's.
    # (We skip the items the preview is wearing, too: we'd model them as fitting
    # the base pet type's body, but they're drawn on the style's.)
    raise Pet::ModelingDisabled unless Rails.configuration.modeling_enabled
    viewer_data = Neopets::CustomPets.fetch_viewer_data(
      "@#{style[:preview_image_hash]}")
    alt_style = Pet::ModelingSnapshot.new(viewer_data).alt_style
    if alt_style.nil?
      raise SkippedEntry, "its preview isn't wearing a style"
    elsif alt_style.id != style[:oii]
      raise SkippedEntry, "its preview is wearing style #{alt_style.id} instead"
    end

    alt_style.save!
    alt_style
  rescue Pet::ModelingDisabled
    raise
  rescue SkippedEntry => error
    # We just log this, rather than send it to Sentry: we're not sure yet what
    # previews show for some styles (e.g. Prismatic variants, which list their
    # base style too), and it'd be noise every day if it's expected.
    @log.call "⚠️  Skipping #{label}: #{error.message}"
    remember_failure(style)
    nil
  rescue => error
    @log.call "⚠️  Failed to model #{label}, skipping: " +
      PetType::RainbowPoolImport.safe_message(error)
    Sentry.capture_exception(error, tags: SENTRY_TAGS,
      contexts: { style: { label: } })
    remember_failure(style)
    nil
  end

  def remember_failure(style)
    Rails.cache.write(failure_cache_key(style), true,
      expires_in: RETRY_FAILURES_AFTER)
  end

  def failure_cache_key(style)
    ["styling_studio_modeling/failed", style[:oii]]
  end

  class SkippedEntry < StandardError; end
end

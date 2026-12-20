require_relative '../../rails_helper'
require_relative '../../support/mocks/custom_pets'

RSpec.describe AltStyle::StylingStudioModeling do
  fixtures :colors, :species, :zones

  let(:log) { [] }

  before do
    allow(Sentry).to receive(:capture_exception)
    allow(Sentry).to receive(:capture_message)
    allow(DiscordNotifier).to receive(:notify_placeholder_color)
    # The test env uses a null cache; use a real one, to remember failures.
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
  end

  # The `studiojetsam` mock is a Blue Jetsam wearing style 87458, a Nostalgic
  # Robot Jetsam. (Like real scis for styles, it has no `original_biology`.)
  def style(oii: 87458, name: "Nostalgic Robot Jetsam",
      preview_image_hash: "studiojetsam")
    {oii:, name:, image: "https://images.neopets.com/items/nos_robot_jetsam.gif",
      limited: false, preview_image_hash:}
  end

  def model(styles, **options)
    AltStyle::StylingStudioModeling.new(styles,
      log: ->(message) { log << message }, **options).run!
  end

  it "models a style we don't have, from its preview" do
    modeled = model([style])
    alt_style = AltStyle.find(87458)
    expect(modeled).to eq [alt_style]
    expect(alt_style.color).to eq colors(:robot)
    expect(alt_style.species).to eq Species.find_by_name!("Jetsam")
    expect(alt_style.body_id).to eq 378
    expect(alt_style.swf_assets.map(&:remote_id)).to eq [56223]
  end

  # The base pet type is often one we don't have, like for colors no one paints
  # their pets, and we couldn't make it from a style's data anyway: the only
  # body ID there is the style's. So we don't need it, and don't touch it.
  # (We compare counts, not expect zero, because other specs' fixtures, like
  # `pet_types` and `items`, can still be in the database.)
  it "doesn't need, create, or save the base pet type, or a Pet" do
    expect(PetType.exists?(species: Species.find_by_name!("Jetsam"),
      color: colors(:blue))).to be false
    expect { expect(model([style])).to eq [AltStyle.find(87458)] }.
      not_to change { [PetType.count, Pet.count] }
  end

  # They'd be modeled as fitting the base pet type's body, but they're drawn on
  # the style's.
  it "doesn't model the items the preview is wearing" do
    expect { model([style]) }.not_to change { Item.count }
  end

  it "doesn't change the base pet type, if we have it" do
    Pet.load("Blue_Jetsam").save!
    pet_type = PetType.find_by!(species: Species.find_by_name!("Jetsam"),
      color: colors(:blue))
    expect { model([style]) }.
      not_to change { pet_type.reload.attributes }
  end

  it "creates a placeholder for a color we don't have yet" do
    colors(:robot).destroy!
    model([style])
    expect(AltStyle.find(87458).color.name).to eq "color 62"
  end

  it "doesn't model a style we already have" do
    model([style])
    expect(Neopets::CustomPets).not_to receive(:fetch_viewer_data)
    expect(model([style])).to be_empty
  end

  it "skips styles without a preview" do
    expect(Neopets::CustomPets).not_to receive(:fetch_viewer_data)
    expect(model([style(preview_image_hash: nil)])).to be_empty
  end

  it "only models each style once, even if it's listed twice" do
    expect(Neopets::CustomPets).to receive(:fetch_viewer_data).
      once.and_call_original
    model([style, style])
  end

  it "skips a preview that's wearing a different style" do
    modeled = model([style(oii: 12345)])
    expect(modeled).to be_empty
    expect(AltStyle.exists?(12345)).to be false
    expect(AltStyle.exists?(87458)).to be false
    expect(log).to include(/wearing style 87458 instead/)
  end

  it "models at most `max_to_model` styles per run" do
    expect(Neopets::CustomPets).to receive(:fetch_viewer_data).
      once.and_call_original
    model([style, style(oii: 12345)], max_to_model: 1)
    expect(log).to include(/Modeling 1 of the 2/)
  end

  it "skips modeling when modeling is disabled" do
    allow(Rails.configuration).to receive(:modeling_enabled).and_return(false)
    expect(Neopets::CustomPets).not_to receive(:fetch_viewer_data)
    expect(model([style])).to be_empty
    expect(log).to include(/Modeling is disabled/)
  end

  context "when a style fails to model" do
    before do
      allow(Neopets::CustomPets).to receive(:fetch_viewer_data).
        and_raise(Neopets::CustomPets::DownloadError, "oh no")
    end

    it "reports it, and carries on" do
      expect(model([style])).to be_empty
      expect(Sentry).to have_received(:capture_exception).
        with(Neopets::CustomPets::DownloadError, anything)
      expect(log).to include(/Failed to model Nostalgic Robot Jetsam/)
    end

    it "doesn't retry it until later" do
      model([style])
      model([style])
      expect(Neopets::CustomPets).to have_received(:fetch_viewer_data).once
    end
  end
end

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

  context "with the style's base pet type already modeled" do
    before { Pet.load("Blue_Jetsam").save! }

    it "models a style we don't have, from its preview" do
      modeled = model([style])
      alt_style = AltStyle.find(87458)
      expect(modeled).to eq [alt_style]
      expect(alt_style.color).to eq colors(:robot)
      expect(alt_style.species).to eq Species.find_by_name!("Jetsam")
      expect(alt_style.body_id).to eq 378
      expect(alt_style.swf_assets.map(&:remote_id)).to eq [56223]
    end

    it "creates a placeholder for a color we don't have yet" do
      colors(:robot).destroy!
      model([style])
      expect(AltStyle.find(87458).color.name).to eq "color 62"
    end

    it "doesn't model a style we already have" do
      model([style])
      expect(Pet).not_to receive(:load)
      expect(model([style])).to be_empty
    end

    it "skips styles without a preview" do
      expect(Pet).not_to receive(:load)
      expect(model([style(preview_image_hash: nil)])).to be_empty
    end

    it "only models each style once, even if it's listed twice" do
      expect(Pet).to receive(:load).once.and_call_original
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
      expect(Pet).to receive(:load).once.and_call_original
      model([style, style(oii: 12345)], max_to_model: 1)
      expect(log).to include(/Modeling 1 of the 2/)
    end

    it "skips modeling when modeling is disabled" do
      allow(Rails.configuration).to receive(:modeling_enabled).and_return(false)
      expect(model([style])).to be_empty
      expect(log).to include(/Modeling is disabled/)
    end
  end

  context "without the style's base pet type modeled" do
    # We can't save a style's sci on the first occurrence of its pet type,
    # because the body ID we get is the style's, not the pet type's.
    it "skips it, and carries on" do
      modeled = model([style])
      expect(modeled).to be_empty
      expect(Sentry).to have_received(:capture_exception).
        with(Pet::UnexpectedDataFormat, anything)
    end

    it "doesn't retry it until later" do
      model([style])
      expect(Pet).not_to receive(:load)
      model([style])
    end
  end
end

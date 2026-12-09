class Pet < ApplicationRecord
  belongs_to :pet_type

  attr_reader :items, :pet_state, :alt_style

  def load!(timeout: nil)
    raise ModelingDisabled unless Rails.configuration.modeling_enabled

    viewer_data_hash = Neopets::CustomPets.fetch_viewer_data(name, timeout:)
    use_modeling_snapshot(ModelingSnapshot.new(viewer_data_hash))
  end

  def use_modeling_snapshot(snapshot)
    self.pet_type = snapshot.pet_type
    @pet_state = snapshot.pet_state
    @alt_style = snapshot.alt_style
    @items = snapshot.items
  end

  def wardrobe_query
    {
      name: self.name,
      color: self.pet_type.color_id,
      species: self.pet_type.species_id,
      pose: self.pet_state&.pose,
      state: self.pet_state&.id,
      objects: self.items.map(&:id),
      style: self.alt_style ? self.alt_style.id : nil,
    }.to_query
  end

  def contributables
    contributables = [pet_type, @pet_state, @alt_style].filter(&:present?)
    items.each do |item|
      contributables << item
      contributables += item.pending_swf_assets
    end
    contributables
  end

  before_validation do
    pet_type.save!
    @pet_state.save! if @pet_state

    if @items
      @items.each do |item|
        item.save! if item.changed?
        item.handle_assets!
      end
    end

    if @alt_style
      @alt_style.save!
    end
  end

  # If another request saves this same new pet while we're still loading it
  # (e.g. a double-submitted form), our insert will hit the unique index on
  # `name`. In that case, save what we loaded onto their copy of the pet.
  def save!(...)
    super
  rescue ActiveRecord::RecordNotUnique
    # Use a locking read: inside a transaction, a plain read could see a
    # snapshot from before the other request committed its pet.
    existing = Pet.lock("LOCK IN SHARE MODE").find_by(name:) if new_record?
    raise if existing.nil?

    existing.copy_loaded_data_from(self)
    existing.save!
  end

  def self.load(name, **options)
    pet = Pet.find_or_initialize_by(name: name)
    pet.load!(**options)
    pet
  end

  protected

  def copy_loaded_data_from(other)
    self.pet_type = other.pet_type
    @pet_state = other.pet_state
    @alt_style = other.alt_style
    @items = other.items
  end

  class UnexpectedDataFormat < RuntimeError;end
  class ModelingDisabled < RuntimeError;end
end

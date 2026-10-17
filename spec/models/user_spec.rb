require "rails_helper"

RSpec.describe User, type: :model do
  describe "#email_address" do
    it "round-trips through the delegate, canonicalized" do
      user = FactoryBot.build(:user)
      user.email_address = " X@Y.com "

      expect(user.email_address).to eq("x@y.com")
    end
  end

  describe "uniqueness" do
    it "does not allow two Users to point at the same EmailAddress" do
      ea = FactoryBot.create(:email_address)
      FactoryBot.create(:user, email_address: ea.address)

      dup = FactoryBot.build(:user, email_address: ea.address)

      expect(dup).not_to be_valid
      expect(dup.errors[:email_address_id]).to include("has already been taken")
    end

    it "raises RecordNotUnique under a true race on the unique index" do
      ea = FactoryBot.create(:email_address)
      FactoryBot.create(:user, email_address: ea.address)

      dup = User.new(email_address_record: ea, password_digest: "x")

      # save(validate: false) bypasses the uniqueness validator so the DB's
      # unique index is what actually raises — proving the index, not just
      # the validator, guards against a true concurrent race.
      expect { dup.save(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  it "is invalid without an email address" do
    user = FactoryBot.build(:user)
    user.email_address_record = nil

    expect(user).not_to be_valid
  end

  describe "password length" do
    it "requires at least 8 characters when password is assigned" do
      user = FactoryBot.build(:user, password: "short")
      expect(user).not_to be_valid
      expect(user.errors[:password]).to be_present
    end

    it "does not validate length when password= was never called" do
      ea = FactoryBot.create(:email_address)
      user = User.new(email_address_record: ea, password_digest: BCrypt::Password.create("whatever"))
      expect(user).to be_valid
    end
  end

  describe "#authenticate" do
    it "returns the user on a matching password" do
      user = FactoryBot.create(:user, password: "passwordnjR5ywKTD9IX")
      expect(user.authenticate("passwordnjR5ywKTD9IX")).to eq(user)
    end

    it "returns false on a mismatched password" do
      user = FactoryBot.create(:user, password: "passwordnjR5ywKTD9IX")
      expect(user.authenticate("wrong")).to be false
    end
  end

  it "cannot have a nil password_digest" do
    user = FactoryBot.build(:user)
    user.password_digest = nil
    expect(user).not_to be_valid
  end
end

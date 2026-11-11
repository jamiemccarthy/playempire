# The country names a direct message was addressed to, as the sender typed
# them, for the sender's Sent list. Deliveries can't stand in for it: a
# recipient blocked either way is dropped silently, and listing deliveries
# would tell the sender who blocked them (D-41).
class AddAddressedToToMessages < ActiveRecord::Migration[8.1]
  def change
    add_column :messages, :addressed_to, :string, array: true, default: [], null: false
  end
end

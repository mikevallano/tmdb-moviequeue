class AddActorIdsToMovies < ActiveRecord::Migration[8.1]
  def change
    add_column :movies, :actor_ids, :integer, array: true, default: []
  end
end

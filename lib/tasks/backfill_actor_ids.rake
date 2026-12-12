# frozen_string_literal: true

# One-off task for issue #598. Remove once production is backfilled.
#
# Trial run:  LIMIT=20 rake tmdb_data:backfill_actor_ids
# Full run:   rake tmdb_data:backfill_actor_ids
# From console: ActorIdsBackfill.run(limit: 20)  # or ActorIdsBackfill.run for everything

namespace :tmdb_data do
  desc 'Backfill movies.actor_ids from TMDB (one-off). Optional LIMIT env var.'
  task backfill_actor_ids: :environment do
    limit = ENV['LIMIT'].presence&.to_i
    ActorIdsBackfill.run(limit: limit)
  end
end

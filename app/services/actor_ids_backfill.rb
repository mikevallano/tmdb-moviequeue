# frozen_string_literal: true

# One-off backfill for movies.actor_ids (issue #598). Remove once production is backfilled.
#
# Refreshes every movie that has no actor_ids yet via MovieDataService.update_movie.
# Safe to re-run: it only picks up movies that still have no actor_ids.
module ActorIdsBackfill
  PAUSE_SECONDS = 0.1
  DEFAULT_RETRY_AFTER_SECONDS = 10
  PROGRESS_EVERY = 100

  class << self
    def run(limit: nil, pause: PAUSE_SECONDS, out: $stdout)
      results = { updated: [], not_found: [], failed: [] }

      each_with_progress(missing_actor_ids.limit(limit), out) do |movie|
        results[backfill_movie(movie, out)] << movie.tmdb_id
        sleep(pause) if pause.positive?
      end

      print_summary(results, out)
      results
    end

    private

    def each_with_progress(movies, out)
      total = movies.count
      out.puts "*** Backfilling actor_ids for #{total} movies..."
      movies.find_each.with_index(1) do |movie, index|
        yield movie
        out.puts "*** Progress: #{index}/#{total}" if (index % PROGRESS_EVERY).zero?
      end
    end

    def missing_actor_ids
      Movie.where('cardinality(actor_ids) = 0')
    end

    # Returns :updated, :not_found, or :failed
    def backfill_movie(movie, out)
      refresh_with_one_retry(movie, out) ? :updated : :not_found
    rescue StandardError => e
      out.puts "Failed: #{movie.title}. tmdb_id: #{movie.tmdb_id}. #{e.class}: #{e.message}"
      :failed
    end

    def refresh_with_one_retry(movie, out)
      MovieDataService.update_movie(movie)
    rescue Tmdb::Client::RateLimitError => e
      wait = e.retry_after.to_i.positive? ? e.retry_after : DEFAULT_RETRY_AFTER_SECONDS
      out.puts "Rate limited by TMDB. Waiting #{wait}s before retrying tmdb_id: #{movie.tmdb_id}"
      sleep(wait)
      MovieDataService.update_movie(movie)
    end

    def print_summary(results, out)
      out.puts '*** Backfill complete.'
      out.puts "*** Updated: #{results[:updated].size}"
      out.puts "*** Not found on TMDB: #{results[:not_found].size}. tmdb_ids: #{results[:not_found]}"
      out.puts "*** Failed: #{results[:failed].size}. tmdb_ids: #{results[:failed]}"
      out.puts "*** Still missing actor_ids: #{missing_actor_ids.count}"
    end
  end
end

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActorIdsBackfill do
  subject(:results) { described_class.run(pause: 0, out: out) }

  let(:out) { StringIO.new }
  let!(:movie_one) { create(:movie, actors: ['Actor 1'], actor_ids: []) }
  let!(:movie_two) { create(:movie, actors: ['Actor 2'], actor_ids: []) }
  let(:movie_one_outcome) { -> { true } }

  # Raises a rate limit error on the first call, then succeeds
  def rate_limited_once(retry_after:)
    calls = 0
    lambda {
      calls += 1
      raise Tmdb::Client::RateLimitError.new(retry_after: retry_after) if calls == 1

      true
    }
  end

  before do
    create(:movie, title: 'Already Has Ids', actors: ['Actor 3'], actor_ids: [3])
    allow(described_class).to receive(:sleep)
    allow(MovieDataService).to receive(:update_movie).with(movie_one) { movie_one_outcome.call }
    allow(MovieDataService).to receive(:update_movie).with(movie_two).and_return(true)
  end

  context 'when every refresh succeeds' do
    it 'refreshes movies without actor_ids' do
      expect(results[:updated]).to contain_exactly(movie_one.tmdb_id, movie_two.tmdb_id)
    end

    it 'skips movies that already have actor_ids' do
      results
      expect(MovieDataService).not_to have_received(:update_movie).with(Movie.find_by(title: 'Already Has Ids'))
    end
  end

  context 'with a limit' do
    it 'refreshes at most that many movies' do
      expect(described_class.run(limit: 1, pause: 0, out: out)[:updated].size).to eq(1)
    end
  end

  context 'when TMDB no longer has a movie' do
    let(:movie_one_outcome) { -> { false } }

    it 'records it as not found' do
      expect(results).to include(not_found: [movie_one.tmdb_id], updated: [movie_two.tmdb_id])
    end
  end

  context 'when a refresh raises an error' do
    let(:movie_one_outcome) { -> { raise StandardError, 'boom' } }

    it 'records the failure and keeps going' do
      expect(results).to include(failed: [movie_one.tmdb_id], updated: [movie_two.tmdb_id])
    end

    it 'logs the error' do
      results
      expect(out.string).to include('boom')
    end
  end

  context 'when TMDB rate limits once' do
    let(:movie_one_outcome) { rate_limited_once(retry_after: 5) }

    it 'retries and succeeds' do
      expect(results[:updated]).to contain_exactly(movie_one.tmdb_id, movie_two.tmdb_id)
    end

    it 'waits for the retry-after seconds' do
      results
      expect(described_class).to have_received(:sleep).with(5)
    end

    context 'without a retry-after header' do
      let(:movie_one_outcome) { rate_limited_once(retry_after: nil) }

      it 'waits the default number of seconds' do
        results
        expect(described_class).to have_received(:sleep).with(described_class::DEFAULT_RETRY_AFTER_SECONDS)
      end
    end
  end

  context 'when TMDB rate limits the retry too' do
    let(:movie_one_outcome) { -> { raise Tmdb::Client::RateLimitError } }

    it 'records the failure and keeps going' do
      expect(results).to include(failed: [movie_one.tmdb_id], updated: [movie_two.tmdb_id])
    end

    it 'only retries once' do
      results
      expect(MovieDataService).to have_received(:update_movie).with(movie_one).twice
    end
  end
end

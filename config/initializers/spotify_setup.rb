RSpotify::authenticate(ENV["SPOTIFY_ID"], ENV["SPOTIFY_SECRET"]) if !Rails.env.test? && ENV["SPOTIFY_ID"] && ENV["SPOTIFY_SECRET"]

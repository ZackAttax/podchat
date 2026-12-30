# PodChat

PodChat lets listeners search Spotify shows, play embedded episodes and discuss them with timestamped comments and replies.

## Local setup

Use Ruby 3.4.13 with Bundler 2.7.0, a running PostgreSQL server with a local role that can create databases, and Redis on 127.0.0.1:6379 (database 1) for development broadcasts. For a single local server without Redis use `PODCHAT_ASYNC_CABLE=1 bin/dev`. Install native build tools and libpq headers if your platform needs them. With mise, run `mise install` and use an activated shell or prefix commands with `mise exec --`.

Check that DATABASE_URL is unset and PGHOST and PGPORT select your local server. Rails prepares pod_chat_development and pod_chat_test. Use a disposable local cluster and its superuser when running the tests below.

```sh
ruby -v
gem install bundler -v 2.7.0 --no-document
bundle config set --local path vendor/bundle
bundle install
bin/rails db:prepare
bin/rails tailwindcss:build
PARALLEL_WORKERS=1 bin/rails test
bin/rails zeitwerk:check
bin/dev
```

Open http://127.0.0.1:3000/ and follow Sign in. bin/dev installs Foreman if needed and runs Puma and the Tailwind watcher. Use Ctrl-C to stop both. No Node build is required. For one file run `bin/rails test test/controllers/comments_controller_test.rb`. Tests use the Action Cable test adapter. Build CSS before rendering pages on a fresh checkout.

## Reproduce CI locally

Install the locked bundle with Ruby 3.4.13 and Bundler 2.7.0 as above, and install Google Chrome for the headless system tests. Selenium can download a matching ChromeDriver when needed. Use a fresh checkout without `.env`, `.env.test`, or `.env.test.local` files and leave integration credentials unset. Rails uses test adapters for Action Cable and email.

Start a disposable local PostgreSQL cluster and connect as its local superuser. Rails uses this role to load fixtures with foreign keys. Set `PGHOST` to the cluster's absolute Unix socket directory and `PGPORT` if it uses a custom port. The check below verifies that Rails resolves `pod_chat_test` through that socket before preparing the schema.

```sh
(
  set -e
  unset DATABASE_URL PRIMARY_DATABASE_URL PGHOSTADDR PGSERVICE
  export RAILS_ENV=test CI=true

  bin/rails runner - <<'RUBY'
socket = ENV.fetch("PGHOST", "")
abort "Set PGHOST to the disposable cluster's Unix socket directory" unless
  socket.start_with?("/") && File.directory?(socket) && !socket.include?(",")

config = ActiveRecord::Base.configurations.configs_for(env_name: "test", name: "primary")
overrides = ENV.values_at("DATABASE_URL", "PRIMARY_DATABASE_URL", "PGHOSTADDR", "PGSERVICE")
connection = config&.configuration_hash
abort "Rails must target pod_chat_test through PGHOST" unless
  config&.database == "pod_chat_test" && connection[:adapter] == "postgresql" &&
    connection.values_at(:host, :hostaddr, :port, :service).all?(&:nil?) &&
    overrides.all?(&:nil?)
RUBY

  psql --dbname=postgres --command='\conninfo'
  bin/rails db:prepare
  bin/rails tailwindcss:build
  PARALLEL_WORKERS=1 bin/rails test
  bin/rails zeitwerk:check
  bin/rails test:system
)
```

To run just the browser smoke test after preparing the database and building CSS, use `bin/rails test test/system/sign_in_test.rb`.

## Integrations

Leave credentials unset for offline tests and the public landing page. Put local secrets in ignored .env only. Never commit real tokens or config/master.key.

- SPOTIFY_ID and SPOTIFY_SECRET enable the catalog to authenticate on its first request. Restart after changing them. Register the exact callback http://127.0.0.1:3000/users/auth/spotify/callback and start from that same origin. Devise posts to /users/auth/spotify. Requested scopes are in config/initializers/devise.rb. Use a permitted test account.
- SENDGRID_API_KEY enables SMTP delivery. Development currently uses SendGrid too. Registration confirmation and password recovery need working mail settings.
- Deployment uses DATABASE_URL or POD_CHAT_DATABASE_PASSWORD, REDIS_URL, Rails credentials via RAILS_MASTER_KEY as needed, and the usual PORT, RAILS_MAX_THREADS, RAILS_LOG_TO_STDOUT and RAILS_SERVE_STATIC_FILES settings. Dockerfile builds assets and fly.toml runs db:prepare on release. Check the Fly volume mounted at /rails/public before deploying as it can mask built assets.

## Where to work

Routes start at ApplicationController#index. Devise protects PodcastsController and EpisodesController. SpotifyApi wraps US-market catalog calls. User stores OAuth credentials for sign-in. PostgreSQL stores users, comments and replies, with Spotify episode IDs as strings. The comment form captures the player position when the listener starts typing. If playback starts mid-draft, it captures the first position the player reports. Until then, the listener can post at the episode start. Comment and Reply broadcast Turbo updates after commit. Views use ViewComponent, importmap, Stimulus and the Spotify iframe API.

## Repairing legacy comments

Comments require 1–5,000 characters of nonblank text, a Spotify episode ID, and a whole number of milliseconds. The migration keeps original values it repairs in `comments.legacy_values` and keeps each comment, author, and reply association. Overlong text is shortened in the discussion, with the full text retained. Old missing or negative positions sort at zero and display “Timestamp unavailable.”

Comments with an unrecognized episode ID remain in the database with their replies and original value, unattached to an episode page. If you can verify the correct episode or timestamp from another source, update the field and clear its key from `legacy_values` in the same write. Clear the `content` key after resolving a preserved text value so a migration rollback retains the correction.

## Verification limits

Live OAuth, catalog access, playback, SendGrid delivery and multi-browser Redis broadcasts require separate checks. Spotify [development-mode changes](https://developer.spotify.com/documentation/web-api/tutorials/february-2026-migration-guide) limit search to ten items and can omit profile email. The current signup flow requires email. Check app quota mode and profile fields before relying on Spotify sign-in. Treat stored access and refresh tokens as sensitive. The current schema stores them as strings.

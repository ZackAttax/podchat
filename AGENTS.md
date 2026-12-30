# Working on PodChat

- Start with `git status -sb` and README.md. Keep work on a topic branch. Do not push, deploy, run Fly release commands or connect to production without Zack's approval.
- Match Ruby in .ruby-version, Gemfile, .mise.toml and Dockerfile. Keep the Linux lockfile platforms for Fly. Rails defaults are pinned separately in config/application.rb.
- Use a local PostgreSQL socket and separate development/test databases. Check database targeting before preparing the schema. Never print .env, credentials, OAuth payloads or real tokens.
- Run `bin/rails tailwindcss:build`, `PARALLEL_WORKERS=1 bin/rails test` and `bin/rails zeitwerk:check`. For UI changes run `bin/dev`, visit / and /users/sign_in and check the affected flow.
- Mock Spotify at SpotifyApi in tests. Catalog data lives on Spotify. Comment.episode is a Spotify ID and timestamp is milliseconds. Check the nested reply routes, Turbo targets and ViewComponents when changing discussion rendering.
- Preserve Devise confirmation, OmniAuth POST initiation and CSRF protection. Never infer identity from a missing email or log callback parameters.

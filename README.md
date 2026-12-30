# README

* Ruby version
Ruby 3.2.2
Rails 7.0.8

* This is an app to chat about podcast

## Amp orbs

Amp runs `.agents/setup` when preparing a fresh or outdated project snapshot. It installs
the Ruby version in `.ruby-version`, the Bundler version in `Gemfile.lock`, locked gems,
Foreman, PostgreSQL, Redis, and a ChromeDriver matching the orb's existing Chrome. Ruby
uses a prebuilt x86_64 Linux archive, so setup does not compile Ruby from source.

Setup prepares the local development and test databases and builds Tailwind. It ignores
database URLs, Spotify credentials, and dotenv files during those commands, so snapshot
preparation needs no external service credentials. It does not change the app's Ruby or
Rails versions, update the lockfile, or seed accounts. PostgreSQL durability is disabled
only inside the disposable orb; do not use this setup on a shared or production machine.

Installed packages and gems remain in Amp's snapshot. Repeated setup checks the installed
versions and runs `bundle check` before attempting downloads. `.agents/resume` starts the
local PostgreSQL and Redis system services if needed and checks that both respond. Ruby
is available in new login shells through the PATH entry that Amp preserves in snapshots.

After setup, use `bin/rails test` for the Rails suite. Browser tests can use the installed
Chrome and ChromeDriver with Selenium's headless Chrome driver. Development web servers
remain opt-in and should run under `amp orb service start`, rather than inside setup.

The lifecycle files must reach the project's base branch before future orbs use them.

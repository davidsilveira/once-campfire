# Agent Guidelines

Campfire: Rails app (Ruby in `.ruby-version`), SQLite, Redis, Hotwire + importmap (no Node build).

## Environment

- Redis must be reachable at `localhost:6379` (or `REDIS_URL`) for tests and the server.
- System packages: `sqlite3`, `libvips`, `libheif`, `ffmpeg`; system tests also need headless Chrome.
- Non-interactive setup: `bundle install && bin/rails db:prepare`. Don't use `bin/setup` in
  sandboxes: it needs `gum`, `sudo` and Docker.

## Verify before opening a PR

Run what CI (`.github/workflows/ci.yml`) runs, for the parts you touched:

- `bin/rubocop` (rubocop-rails-omakase; fix offenses, don't disable cops)
- `bin/brakeman --no-pager`
- `bin/rails test` and, for UI changes, `bin/rails test:system`
- `bin/rails herb:check` when you change `.erb` templates
- `actionlint` and `zizmor .` when you change `.github/workflows/` (versions in `mise.toml`)

Don't use `bin/ci` as the check: its last step calls `gh signoff`.

## Rules

- Tests are Minitest with fixtures (`test/fixtures`); network is blocked by WebMock. Add or
  update a test for every behavior change.
- Ruby version lives in three places: `.ruby-version`, `Dockerfile` and `Dockerfile-export`
  (`ARG RUBY_VERSION`). Change them together.
- Pin GitHub Actions to a full commit SHA with a version comment, and keep `permissions:` minimal.
- Keep PRs small and scoped to one task; don't add gems without stating why in the PR.

## Releasing

Release from `main` with `bin/release <version>`. Then update the version and changelog on once.com: read `AGENTS.md` in the [basecamp/once.com](https://github.com/basecamp/once.com) repo before making changes there.

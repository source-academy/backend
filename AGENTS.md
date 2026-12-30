# Instructions for AI agents

## Commands

Use `mix`, with the Elixir and OTP versions of the README and `.github/workflows/ci.yml` (a different Elixir can format differently). The tests need PostgreSQL (see the README).

* Format: `mix format` (`mix format --check-formatted` is what CI runs).
* Lint: `mix credo`
* Test: `mix test` (it creates and migrates the test database first), e.g. `mix test test/cadet_web/controllers/<file>_test.exs` for one file. CI runs `mix coveralls.github`.
* Types: `mix dialyzer`
* Set up the database: `mix ecto.setup`; reset it: `mix ecto.reset`.
* The tests that talk to external HTTP services replay recorded cassettes (`test/fixtures/vcr_cassettes`, `test/fixtures/custom_cassettes`); recording a new one needs real credentials, so do not re-record to make a test pass.

## Comments

* Write no comment by default. Add one only to say why: a constraint, a non-obvious decision, a workaround, an invariant, or a trap.
* Never say what the code already says. Never tell history: no issue or pull request numbers (a TODO is the exception, below), review findings, "used to" or "previously". That belongs in the commit message and the pull request.
* No commented-out code. Delete it; git remembers.
* A TODO links an issue: `TODO(#123): ...`. This is the one place for an issue number in a comment, because the link is what keeps the TODO from rotting. `mix credo` fails on a TODO or FIXME without one (`credo/checks/todo_needs_issue.ex`).
* When you change or delete code, fix or delete the comments about it.
* `@moduledoc` and `@doc` are documentation, not comments: keep them on public modules and functions (`mix inch.report` measures them), and write `@moduledoc false` for a module that is not public.
* Tool directives are code: leave `# credo:disable-for-next-line` and similar as they are.
* Generated, never hand-edited: `_build`, `deps`, `doc` and `cover` (not committed).
* Leave alone when cleaning up comments: `priv/repo/migrations` (applied migrations are history) and `test/fixtures`.
* To clean up existing comments, follow the guide <https://docs.sourceacademy.org/developer/comment-cleanup> (source: `app/developer/comment-cleanup.md` in the `docs` repository).

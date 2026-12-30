# Source Academy backend

[![Coverage Status](https://coveralls.io/repos/github/source-academy/backend/badge.svg?branch=main)](https://coveralls.io/github/source-academy/backend?branch=main)
[![License](https://img.shields.io/github/license/source-academy/backend)](https://github.com/source-academy/backend/blob/main/LICENSE)

This is the backend of [Source Academy](https://sourceacademy.org): the web application behind the frontend. Its code is called Cadet, for historical reasons.

- `main` is the main development branch, and may be broken, buggy, unstable, etc. It may not work with the frontend, if there are frontend changes that have not yet been merged.
- `stable` is the stable branch and should work with the stable branch of the frontend. Note that `stable` may not have stable history!

## Developer setup

You need Elixir and Erlang/OTP in the versions of [`.tool-versions`](.tool-versions), and PostgreSQL 12 or later (tested up to 18). A different version of Elixir may, for example, format differently.

The simplest way to get PostgreSQL is [Docker](https://docs.docker.com/get-docker/). This runs it on port 5432 without password authentication, which is safe only for a database that you access from your own machine:

```bash
docker run --name sa-backend-db -e POSTGRES_HOST_AUTH_METHOD=trust -p 5432:5432 -d postgres
```

Then:

```bash
cp config/dev.secrets.exs.example config/dev.secrets.exs   # and replace the values
mix deps.get      # if fetching from the registry fails, run `mix local.hex --force` first
mix ecto.setup    # create and seed the development database
mix phx.server    # the API is on localhost:4000, its documentation on http://localhost:4000/swagger
```

The [API reference](https://docs.sourceacademy.org/backend/) of the `main` branch is published there on every change.

The seed data is set in `priv/repo/seeds.exs`; after changing it, run `mix ecto.reset`.

## Test

```bash
mix test
mix format --check-formatted
mix credo
```

## Documentation

- [Working on the backend](docs/development.md): the layout of the code, adding endpoints, authentication, MQTT for Sling, access tokens, the style guide, deployment, migrations and the entity-relationship diagram.
- [Source Academy documentation](https://docs.sourceacademy.org).

## License

[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](https://opensource.org/licenses/Apache-2.0)

All sources in this repository are licensed under the [Apache License Version 2][apache2].

[apache2]: https://www.apache.org/licenses/LICENSE-2.0.txt

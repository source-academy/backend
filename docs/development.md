# Working on the backend

How to build and test is in the [README](../README.md); this page is for people who work on the code.

## How the code is laid out

It is a [Phoenix](https://www.phoenixframework.org/) application:

- `lib/cadet`: the data and the operations on it (Ecto schemas and the modules that use them), for example `Cadet.Accounts`.
- `lib/cadet_web`: the web interface. `router.ex` maps each route to an action of a controller (`controllers`, and `admin_controllers` for staff), and the views (`views`, `admin_views`) turn the result into JSON.
- `test`: the tests, laid out like `lib`.

For example, a login is a `POST` to `/v2/auth/login`, which the router gives to `AuthController.create`. That signs the user in through `Cadet.Accounts`, and answers with tokens.

## Adding an endpoint

1. **Route:** add it to `lib/cadet_web/router.ex`, in the scope whose pipelines give it the access it needs. There are two scopes under `/v2/courses/:course_id/admin`: the one with `:ensure_staff` admits the roles `staff` and `admin`, and the one with `:ensure_admin` only `admin`, for what could cause substantial damage (the asset routes, for example).
2. **Controller:** name it in the plural if it is a noun (`NotificationsController`); a controller for staff starts with `Admin` (`AdminAssetsController`). An endpoint that is not for staff must itself check whose data it returns: most return only the user's own, while some, such as the leaderboard, show the whole course.
3. **Description:** describe the action with `swagger_path` and its schemas with `swagger_definitions`, as in `lib/cadet_web/controllers/notifications_controller.ex`. Write parameters in paths as `{courseId}`, and keep the summary short, without a full stop. The [API reference](https://docs.sourceacademy.org/backend/) is made from these, and `test/cadet_web/api_description_test.exs` fails if a route has no description.
4. **Tests:** cover who is allowed and who is not, the expected behaviour, and invalid requests (missing or wrong parameters). Say the request and the kind of user in the description of a test, for example `describe "DELETE /:assessment_id, unauthenticated"`.

## Authentication providers

The identity providers that users can sign in with are listed under `identity_providers` in the configuration:

- in development, `config/dev.secrets.exs` (see [`config/dev.secrets.exs.example`](../config/dev.secrets.exs.example));
- in a deployed release, `/etc/cadet.exs`, or the file that the environment variable `CONFIG` names (see [`config/cadet.exs.example`](../config/cadet.exs.example)).

The kinds are in `lib/cadet/auth/providers`:

- `OpenID`: any OpenID Connect provider, with a claim extractor that reads the username from the provider's token
- `ADFS`
- `GitHub`
- `Config`: fixed test users, for development

A new kind of provider implements the `Cadet.Auth.Provider` behaviour. For another OpenID Connect provider, a claim extractor is usually enough.

## Local development with MQTT

Only needed to test remote execution with [Sling](https://github.com/source-academy/sling). In addition to the [developer setup](../README.md#developer-setup):

1. Set up a local MQTT server.

   One cross-platform solution is Mosquitto. Follow their [instructions](https://mosquitto.org/download/) on how to install it for your system.

2. Update Mosquitto configurations

   We will require two listeners on two different ports: one for listening to the WebSockets connection from Source Academy Frontend, and one to listen for the regular MQTT connection from the EV3. Locate your `mosquitto.conf` file, and add the following lines:

   ```conf
   # Default listener
   listener 1883
   protocol mqtt
   allow_anonymous true

   # MQTT over WebSockets
   listener 9001
   protocol websockets
   allow_anonymous true
   ```

   If necessary, you can change the default port numbers, but it is generally best to stick to the default MQQT/WS ports.

3. Restart the Mosquitto service to apply configuration changes

4. Update configurations in the `config/dev.secrets.exs` file
   Scroll down to the `remote_execution` section near the bottom of the page, uncomment the two keys below, and update their values. Take note that the port numbers should match what you have defined earlier in `mosquitto.conf`.

   - `endpoint_address`: The address the remote device (EV3) should connect to.

     **Example:** `"192.168.139.10:1883"`

   - `ws_endpoint_address`: The address the frontend should connect to.

     **Example:** `"ws://localhost:9001"`

     Take note that you need to include the `ws://` prefix.

   > **Sidenote on connecting from the EV3**
   >
   > Although this value is returned to the remote device, the EV3 uses a hardcoded endpoint value, and simply discards this return value. Hence, the actual value does not matter. However, we still need to set (uncomment) `endpoint_address` to stop the backend from connecting to AWS.

Your backend is now all set up for remote execution using a local MQTT server. To see how to configure the EV3 to use a local MQTT server, check out the [EV3-Source](https://github.com/source-academy/ev3-source) repository.

## Obtaining `access_token` in dev environment

You can obtain an `access_token` JWT for a user with a given role by simply running:

```bash
mix cadet.token <role>
```

For more information, run

```bash
mix help cadet.token
```

## Style Guide

We follow this style guide: <https://github.com/lexmag/elixir-style-guide> and <https://github.com/christopheradams/elixir_style_guide>

Where there is a conflict between the two, the first one (lexmag) shall be the one followed.

## Deploying

A release is built by the `Build release` workflow ([`.github/workflows/cd.yml`](../.github/workflows/cd.yml)) on every push to `stable`, `main`, `deploy` or `deploy-stg`, and published as the GitHub release `latest-<branch>` (`cadet-0.0.1.tar.gz`). `deployment/terraform` describes the AWS infrastructure (EC2, RDS, Lambda, ...).

The Node.js runtime that the Lambdas are meant to use is the version given on the [_Node.js version_](https://docs.sourceacademy.org/developer/node-version) page of the Source Academy documentation (the `source-academy/docs` repository). That page states the intended version only: changing it does not change `runtime` in [`deployment/terraform/lambda.tf`](../deployment/terraform/lambda.tf) or the function that is deployed in AWS, which are checked and updated separately. `lambda.tf` still says `nodejs12.x`, which does not match: it is to be corrected once the runtime of the function that is deployed has been checked in AWS (source-academy/docs#52).

On a server (an Ubuntu instance running systemd), [`deployment/init.sh`](../deployment/init.sh) installs or upgrades the application. Run it as root. It downloads the `latest-deploy` release, stops the `cadet` service, replaces `/opt/cadet`, starts the service again and waits until the application answers.

### Database migrations

**`init.sh` ends by migrating the database:** it runs `bin/cadet rpc Cadet.Release.migrate` ([`lib/cadet/release.ex`](../lib/cadet/release.ex)), which applies every pending migration in `priv/repo/migrations`. A deployment through `init.sh` therefore needs no extra step.

If you deploy a release another way, run the migrations yourself once the new release is running:

```bash
/opt/cadet/bin/cadet rpc Cadet.Release.migrate
```

Things to know before deploying a release that adds a migration (a new file in `priv/repo/migrations`):

- The new release starts **before** it is migrated, so for the few seconds in between, requests that need a new column can fail.
- The deployment scripts neither roll a migration back nor back the database up. Take a database snapshot first if the migration is not purely additive (adding a nullable column is).
- Look at the migration (and the pull request that adds it) before you deploy.

## Entity-Relationship Diagram

Generated with [DBeaver](https://dbeaver.io/) on 19 May 2024

![Entity-Relationship Diagram for cadet](../schema.png)

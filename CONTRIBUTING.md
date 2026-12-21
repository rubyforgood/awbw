# Welcome Contributors! 👋

We ♥ contributors! By participating in this project, you agree to abide by the Ruby for Good [code of conduct](https://github.com/rubyforgood/awbw/blob/main/CODE_OF_CONDUCT.md).

If you're new here, here are some things you should know:

- A great introductory overview of the application is available at the [README](https://github.com/rubyforgood/awbw/blob/main/README.md).
- Issues tagged "Help Wanted" are self-contained and great for new contributors
- Pull Requests are reviewed within a week or so
- Ensure your build passes linting and tests and addresses the issue requirements
- This project relies entirely on volunteers, so please be patient with communication

# Communication 💬

If you have any questions about an issue, comment on the issue, open a new issue, or ask in [the RubyForGood slack](https://join.slack.com/t/rubyforgood/shared_invite/zt-2k5ezv241-Ia2Iac3amxDS8CuhOr69ZA). awbw has a `#awbw` channel in the Slack.

Many helpful members are available to answer your questions. Just ask, and someone will be there to help you!

You won't be yelled at for giving your best effort. The worst that can happen is that you'll be politely asked to change something. We appreciate any sort of contributions, and don't want a wall of rules to get in the way of that.

# Getting Started

## Local Environment 🛠️

<details>
<summary><strong>Windows users: Install WSL2 first</strong></summary>

Follow [documentation](https://docs.microsoft.com/en-us/windows/wsl/install-win10) from Microsoft for enabling and installing Windows Subsystem For Linux 2 on your machine.

Make sure to install **Ubuntu** as your Linux distribution. (This should be default.)

As noted [here](https://learn.microsoft.com/en-us/windows/wsl/compare-versions#comparing-features), WSL2 performs poorly when Linux processes try to access Windows files. For that reason, it's recommended that you clone the project to a directory in the Linux file system so the app and tests don't run slowly.

You might also want to try VSCode with [this WSL extension](https://marketplace.visualstudio.com/items?itemName=ms-vscode-remote.remote-wsl) as an IDE that can run on Windows but still access the Linux file system.

**Note:** If you run into any issues with a command not running, restart your machine.

</details>

### Choose Your Setup Path

Either option below will get you a working development environment. Pick whichever suits you best.

<details>
<summary><strong>Option A: Local Setup (without Docker)</strong></summary>

1. Install mise
   - Follow the [mise installation guide](https://mise.jdx.dev/getting-started.html#installing-mise-cli) for your operating system
   - mise will automatically install and manage the Ruby version specified in [`.ruby-version`](.ruby-version) with `mise i`
   - Verify that mise is working by running `mise --version`
2. Install MySQL
   - **macOS**: [Use Homebrew](https://formulae.brew.sh/formula/mysql@8.4)
     ```
     brew install mysql@8.4
     brew services start mysql@8.4
     ```
     `mysql@8.4` is keg-only, so add its `bin` to your PATH (or `brew link mysql@8.4`) — otherwise `bin/setup` can't find the `mysql` client:
     ```
     echo 'export PATH="$(brew --prefix)/opt/mysql@8.4/bin:$PATH"' >> ~/.zshrc
     ```
   - **Windows**: Use WSL2 with Ubuntu - follow [the MariaDB install guide from digital ocean](https://www.digitalocean.com/community/tutorials/how-to-install-mariadb-on-ubuntu-20-04#step-1-installing-mariadb)
   - **Linux/Ubuntu**: Follow [the MariaDB install guide from digital ocean](https://www.digitalocean.com/community/tutorials/how-to-install-mariadb-on-ubuntu-20-04#step-1-installing-mariadb)
   - Alternative (Docker): with docker installed run `mise docker-db` to start the DB only (after cloning the repo)
     - Then uncomment the docker `DATABASE_URL` line in `.env` (`bin/setup` creates `.env` from `.env.sample` when it's missing)

   **Note:** If you receive an error when connecting to the database "Access denied for user 'root'@'localhost'" you may need to [create a root user password](https://phoenixnap.com/kb/access-denied-for-user-root-localhost) (a blank password will work).

3. Clone the project and switch to its directory
4. Run `mise setup`
5. Run `mise server` and visit <http://localhost:3000/> to see the AWBW portal page.
6. Log in as a sample user with the default [credentials](#credentials).

</details>

<details>
<summary><strong>Option B: Docker Setup</strong></summary>

1. Ensure Docker is installed and running on your system
2. Run `cp .env.sample .env` and configure the environment variables (the values in the sample should work though)
3. Run `mise docker-exec bin/setup --skip-server` to install dependencies, setup the DBs, etc
4. Use mise tasks to manage Docker containers. (`mise tasks` for a full list)
   - `mise docker-up` - start containers
5. Visit <http://localhost:3000/> to see the AWBW portal page
6. Log in as a sample user with the default [credentials](#credentials)

**Note:** It's not currently possible to run system tests via Docker, so they are excluded when you run `mise docker-spec`.

</details>

<details>
<summary><strong>Database encoding</strong></summary>

Different schema encodings on Mac vs Linux (utf8mb4 vs utf8) were causing merge challenges in schema.rb.
To ensure consistent encoding across environments, we have configured utf8mb4 encoding in multiple places:

- `config/database.yml` - Sets encoding and collation at the Rails level
- `docker-compose.yml` - Overrides DATABASE_URL with explicit encoding parameters for Docker development
- `docker/mysql/charset.cnf` - Configures MySQL server defaults

You can override database settings by setting the `DATABASE_URL` environment variable in your `.env` file:

```
DATABASE_URL=trilogy://user:password@host:port/database?encoding=utf8mb4&collation=utf8mb4_unicode_ci
```

</details>

## Dev seeds

- Running mise should have run `rake db:seed`
  - This will populate the basic data needed to use the app
- To add more sample data for development, run `rake db:seed:dev`
  - This will add sample workshops, community news, stories, resources, FAQs, payments, and more
  - For details on how the payment system works, see [docs/payments.md](docs/payments.md)
- To see your data
  - The home page will show Workshops, CommunityNews, Resources, Events, and Stories
  - The [Admin Home](http://localhost:3000/admin) provides CRUD access for most models

## Credentials

These credentials work for local development:

- Admin
  - email: <umberto.user@example.com>
  - password: password
- User
  - email: <amy.user@example.com>
  - password: password
- User
  - email: <priya.user@example.com>
  - password: password
- Orphaned Reports
  - email: <orphaned_reports@awbw.org>
  - When users are deleted from the system, their reports are automatically reassigned to this account.

A [staging environment](https://awbw-staging-xzek4.ondigitalocean.app/) is also available — reach out to the repo maintainers if you need access.

<details>
<summary><strong>Codespaces and Dev Container (experimental)</strong></summary>

[![Open in GitHub Codespaces](https://github.com/codespaces/badge.svg)](https://codespaces.new/rubyforgood/awbw/tree/main?quickstart=1)

1. Create the container:
   - To run the container on a Github VM, follow the Codespace link above. You can connect to the Codespace using VSCode or the VSCode web editor.
   - Or follow instructions to [create a new Codespace.](https://docs.github.com/en/codespaces/developing-in-a-codespace/creating-a-codespace-for-a-repository)
2. Wait for the container to start. This will take a few (10-15) minutes since Ruby needs to be installed, the database needs to be created, and the `mise setup` script needs to run
3. Run `mise server`. On the Ports tab, visit the forwarded port 3000 URL marked as Application to see the AWBW portal page.
4. Login as a sample user with the default [credentials](#credentials).

</details>

<details>
<summary><strong>Conductor (parallel AI workspaces)</strong></summary>

[Conductor](https://conductor.build) is an optional macOS platform for running multiple coding agents in parallel, each in its own git worktree. You don't need it to work on this project — it's just one supported way to run isolated workspaces. When used, each workspace gets its own port, database, and session cookie automatically.

The app itself only depends on the generic `WORKSPACE_PORT` environment variable for this isolation. Under Conductor, `config/boot.rb` falls back to Conductor's `CONDUCTOR_PORT` (and the `bin/conductor-*` shell scripts do the same), so a bare `bundle exec rspec` in a workspace still uses that workspace's database. Databases are named after the workspace's folder (`awbw_development_<folder>`, `awbw_test_<folder>`), because Conductor changes and reuses ports. Any other system (or a manual setup) can achieve the same result by exporting `WORKSPACE_PORT` itself.

1. Open the project in Conductor — it will run `bin/conductor-setup` to symlink config files, link any AI files your root checkout has opted into (see [docs/ai](docs/ai/README.md)), and set up a workspace-specific database.
2. The dev server starts on the port assigned to the workspace.
3. When a workspace is archived, `bin/conductor-archive` stops the running server.

Configuration lives in `.conductor/settings.toml`.

**Logs:** Rails logs go to `log/development.log` (not the Conductor terminal). Tail them with `tail -f log/development.log`.

**Browser passwords:** Conductor workspaces use `awbw.local` as the hostname so your browser retains saved passwords across ports. Add this line to `/etc/hosts` once:

```
127.0.0.1	awbw.local
```

</details>

## Troubleshooting 👷🏼‍♀️

Please let us know by opening up an issue! We have many new contributors come through and it is likely what you experienced will happen to them as well.

# 🤝 Code Contribution Workflow

1. **Identify an unassigned issue**. Read more [here](#issues) about how to pick a good issue.
2. **Assign it** to avoid duplicated efforts (or request assignment by adding a comment).
3. **Fork the repo** if you're not a contributor yet. Read about becoming a contributor [here](#becoming-a-repo-contributor).
4. **Create a new branch** for the issue using the format `XXX-brief-description-of-feature`, where `XXX` is the issue number.
5. **Commit fixes locally** using descriptive messages that indicate the affected parts of the app. Read debugging tips [here](#debugging).
6. **Create RSpec tests** to validate that your work fixes the issue (if you need help with this, please reach out!). Read guidelines [here](#writing-browsersystemfeature-testsspecs).
7. **Run the tests** and make sure all tests pass successfully; if any fail, fix the issues causing the failures. Read guidelines [here](#test-before-submitting-pull-requests).
8. Run `rubocop -a` to autocorrect linting issues. Manually fix anything not autocorrected. Read rubocop documentation [here](https://docs.rubocop.org/rubocop/1.82/usage/basic_usage.html).
9. **Final commit** if tests/linting require changes.
10. **Squash smaller commits.** Read guidelines [here](#squashing-commits).
11. **Push** up the branch
12. **Create a pull request** and indicate the addressed issue (e.g. `Resolves #1`) in the title, which will ensure the issue gets closed automatically when the pull request gets merged. Read PR guidelines [here](#pull-requests).
13. **Code review**: At this point, someone will work with you on doing a code review. The automated tests will run linting, rspec, and brakeman tests. If the automated tests give :+1: to the PR merging, we can then do any additional (staging) testing as needed.
14. **Merge**: Finally if all looks good the core team will merge your code in; if your feature branch was in this main repository, the branch will be deleted after the PR is merged.
15. Deploys are currently done about once a week.

## Issues

Please feel free to contribute! While we welcome all contributions to this app, pull-requests that address outstanding Issues _and_ have appropriate test coverage for them will be strongly prioritized. In particular, addressing issues that are tagged with the next milestone should be prioritized higher.

All work is organized by issues.
[Find issues here.](https://github.com/rubyforgood/awbw/issues)

If you would like to contribute, please ask for an issue to be assigned to you.
If you would like to contribute something that is not represented by an issue, please make an issue and assign yourself.
Only take multiple issues if they are related and you can solve all of them at the same time with the same pull request.

## Becoming a Repo Contributor

Users that are frequent contributors and are involved in discussion (join the slack channel! :)) may be given direct Contributor access to the Repo so they can submit Pull Requests directly instead of Forking first.

## Debugging

If starting server directly, via `rails s` or `rails console`, or built-in debugger in RubyMine, or running `bundle exec rspec path/to/spec.rb:line_no`, then you can use `binding.pry` to debug. Drop the pry where you want the execution to pause.

If you want to connect via Shopify Ruby LSP VSCode extension or rdbg, start the server with `bundle exec rdbg -O -n -c -- bin/rails server -p 3000`

## Squashing commits

Consider the balance of "polluting the git log with commit messages" vs. "providing useful detail about the history of changes in the git log". If you have several smaller commits that serve a one purpose, you are encouraged to squash them into a single commit. There's no hard and fast rule here about this (for now), just use your best judgement. Please don't squash other people's commits. Everyone who contributes here deserves credit for their work! :)

Only commit the schema.rb only if you have committed anything that would change the DB schema (i.e. a migration).

## Pull Requests

### Stay scoped

Try to keep your PRs limited to one particular issue, and don't make changes that are out of scope for that issue. If you notice something that needs attention but is out of scope, please [create a new issue](https://github.com/rubyforgood/awbw/issues/new).

### Match the house UI style

Building or changing UI? Follow the patterns in [docs/design/house-style.md](docs/design/house-style.md) instead of inventing new ones. If you add a pattern worth reusing, document it there.

### Add a features seed (optional)

- **Optional** — appreciated, but maintainers can add it if you skip it.
- Shipping a user-facing feature or improvement? Add a file to `db/seeds/features/`.
  - One file per entry: `YYYY-MM-DD-short-slug.yml`.
  - Fields and an example are in [the folder's README](db/seeds/features/README.md).
- `display_status` sets who the announcement is for, not who the feature is for.
  - Admins see every entry — it's their full changelog.
  - `user_facing` (logged-in users) and `public_facing` (everyone) are release announcements.
- **Every change** → one entry, `admin_facing`.
- **Big feature** → also add a second file, `user_facing` or `public_facing`.
  - Name the file `YYYY-MM-DD-user-slug.yml` or `YYYY-MM-DD-public-slug.yml`.
  - A different `name`, the same `released_on`, written for users.

### In-flight pull requests

If you are so inclined, you can open a draft PR as you continue to work on it. Sometimes we want to get a PR up there and going so that other people can review it or provide feedback, but maybe it's incomplete. This is OK, but if you do it, please tag your PR with `in-progress` label so that we know not to review / merge it.

## Tests 🧪

### Writing Browser/System/Feature Tests/Specs

Add a test for your change. If you are adding functionality or fixing a bug, you should add a test!

If you are inexperienced in writing tests or get stuck on one, please reach out for help :)

#### Guidelines

- Prefer request tests over system tests (which run much slower) unless you need to test Javascript or other interactivity
- When creating factories, in each RSpec test, hard code all values that you check with a RSpec matcher. Don't check FactoryBot default values.
- Keep individual tests tightly scoped, only test the endpoint that you want to test.
- You probably don't need to write new tests when simple re-stylings are done (ie. the page may look slightly different but the Test suite is unaffected by those changes).

### Test before submitting pull requests

Before submitting a pull request, run all tests and lints. Fix any broken tests and lints before submitting a pull request.

#### Continuous Integration

- There are GitHub Actions workflows which will run all tests and lints whenever you push a commit to your fork.
- Once your first PR has been merged, all commits pushed to an open PR will also run these workflows.

#### Local testing

- Run all tests with `mise spec` (or `mise docker-spec` if using docker)
- You can run a single test with `mise spec {path_to_test_name}_spec.rb` or on a specific line by appending `:LineNumber`
- If you need to skip a failing test, place `pending("Reason you are skipping the test")` into the `it` block rather than skipping with `xit`. This will allow rspec to deliver the error message without causing the test suite to fail.

```ruby
  it "works!" do
    pending("Need to implement this")
    expect(my_code).to be_valid
  end
```

#### Quick command shortcuts (optional)

The shortcut scripts are opt-in. Link them into place first:

```bash
ln -s docs/ai/scripts ai
```

Then the `ai/` directory contains shortcuts for common tasks:

| Command | What it does |
|---|---|
| `ai/test [args]` | Run RSpec tests (e.g. `ai/test spec/models/user_spec.rb:42`) |
| `ai/lint` | Run RuboCop on all files |
| `ai/lint --fix` | Auto-fix lint issues |
| `ai/server` | Start all dev services (web + vite) |
| `ai/console` | Rails console |
| `ai/routes -g pattern` | Search Rails routes |
| `ai/migrate` | Run database migrations |
| `ai/seed` | Load the full dev sample dataset (`db:seed:dev`) into the workspace DB |

#### AI instruction files (optional)

`AGENTS.md`, `CLAUDE.md`, `.github/copilot-instructions.md`, and the rest of the
AI tooling are opt-in and untracked by default. Pick the ones you want from
[docs/ai](docs/ai/README.md).

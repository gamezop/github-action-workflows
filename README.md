## Collection of reusable workflows

### ci-elixir-push

- Inputs:
    - mix-env
    - mix-app-name
    - img-name
    - github-run-id
    - path-docker-file

- Secrets:
    - DOCKER_HUB_USERNAME
    - DOCKER_HUB_ACCESS_TOKEN
    - GO_MODULES_GITHUB_TOKEN

- Outputs:
    - app-tag

NOTE: [Using outputs from a reusable workflow](https://docs.github.com/en/actions/using-workflows/reusing-workflows#using-outputs-from-a-reusable-workflow)



build-test

main, docker-push-dev return app-id?
*.*.* docker-push-prd return app-id?

## Hosted Elixir dependency cache pilot

Set `dependency_cache_pilot: true` in the caller's `with` block for
`elixir-build-test.yaml`. Removing the input returns to the existing flow.
Keep `compose_via_ecr` and the caller's permissions unchanged. When the
caller uses ECR, the pilot pulls up to three Compose images at a time.

Use this with a single locked Mix app, as in Feedzop. The pilot expects
Elixir 1.17 or later, no local path dependencies, and all dependency
compile inputs in the tracked root `mix.exs`, `mix.lock` and `config/`
tree. Keep `config/runtime.exs` runtime-only. Only opt in if the dependency
sources and build products are safe for readers of the repo's Actions caches.

Branch pushes except Dependabot use an exact key with the runner OS,
image family, architecture, resolved OTP and Elixir versions, Mix environment
and compile inputs. GitHub can serve a matching default-branch cache.
Sibling branch pushes cannot see each other's caches. Other events bypass
the pilot cache and still run the checks.

On a miss, the workflow stores `deps` and `_build/test` together after Mix
checks the lock and compiles dependencies, before application compilation.
Every run checks the lock, loads dependencies, runs formatting, Credo and
tests, and respects the existing coverage setting. Compare job summaries
for hit, miss or bypass and the time spent checking and compiling dependencies.
Compare Compose pull times and total job times separately.

Run `tests/elixir-cache.sh` with Bash, Git, yq v4, sha256sum, tar and the
project's Elixir/OTP. The fixture uses a local Git dependency and simulates
an archive restore. For a hosted check, compare a cold run and a source-only
change on the same branch, then verify a compile-config change misses.

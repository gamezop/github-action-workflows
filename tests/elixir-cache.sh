#!/usr/bin/env bash
# Run the workflow's actual shell steps against an offline Git dependency.
set -euo pipefail
workflow="$(cd "$(dirname "$0")/.." && pwd)/.github/workflows/elixir-build-test.yaml"
steps='.jobs.build_test.steps[]'
identity=$(yq -r "$steps | select(.id == \"identity\") | .run" "$workflow")
verify=$(yq -r "$steps | select(.name == \"Verify and compile locked Mix dependencies\") | .run" "$workflow")
[[ -n "$identity" && -n "$verify" ]]
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export MIX_ENV=test OS=Linux ARCH=X64 ImageOS=ubuntu24 OTP=27 ELIXIR=1.17
export GITHUB_OUTPUT="$scratch/key" GITHUB_STEP_SUMMARY="$scratch/summary"
export MIX_HOME="$scratch/mix" HEX_HOME="$scratch/hex"
mkdir -p "$scratch/probe/lib" "$scratch/app/config" "$scratch/app/test" "$scratch/app/lib"
cd "$scratch/probe"
git init -q
cat >mix.exs <<'EX'
defmodule Probe.MixProject do
  use Mix.Project
  def project, do: [app: :probe, version: "1.0.0"]
end
EX
echo 'defmodule Probe do
  IO.puts("PROBE_COMPILED")
  def value, do: 42
end' >lib/probe.ex
git add .
git -c user.name=fixture -c user.email=fixture@example.org commit -qm fixture

cd "$scratch/app"
git init -q
cat >mix.exs <<'EX'
defmodule Fixture.MixProject do
  use Mix.Project
  def project do
    [app: :fixture, version: "1.0.0", deps: [{:probe, git: Path.expand("../probe", __DIR__)}]]
  end
end
EX
echo 'import Config' >config/config.exs
echo 'import Config' >config/runtime.exs
echo 'defmodule Fixture do
  def value, do: Probe.value()
end' >lib/fixture.ex
echo 'ExUnit.start()' >test/test_helper.exs
echo 'defmodule FixtureTest do
  use ExUnit.Case
  test "fresh test execution", do: assert(Fixture.value() == 42)
end' >test/fixture_test.exs
# Generate a lockfile, then remove the seeded dependency from the checkout.
mix deps.get
mv deps "$scratch/seed-deps"
if [[ -d _build ]]; then mv _build "$scratch/seed-build"; fi
git add mix.exs mix.lock config test lib

key() {
  bash -euo pipefail -c "$identity"
  tail -1 "$GITHUB_OUTPUT"
}
cold=$(key)
[[ "$cold" == key=mix-deps-* ]]
[[ "$(OTP=28 key)" != "$cold" && "$(ELIXIR=1.18 key)" != "$cold" ]]
[[ "$(ARCH=ARM64 key)" != "$cold" && "$(ImageOS=ubuntu26 key)" != "$cold" ]]
CACHE_STATUS=miss bash -euo pipefail -c "$verify" | tee "$scratch/cold"
grep -q PROBE_COMPILED "$scratch/cold"
[[ -d _build/test/lib/probe && ! -e _build/test/lib/fixture/ebin ]]
tar -cf "$scratch/cache.tar" deps _build/test
mix test

# Simulate a fresh checkout with runtime and app edits and an exact restore.
mv deps "$scratch/old-deps"
mv _build "$scratch/old-build"
echo 'config :fixture, refresh: true' >> config/runtime.exs
echo 'defmodule Fixture do
  def value, do: Probe.value() + 1
end' >lib/fixture.ex
echo 'defmodule FixtureTest do
  use ExUnit.Case
  test "edited code executes", do: assert(Fixture.value() == 43)
end' >test/fixture_test.exs
git add config lib test
[[ "$(key)" == "$cold" ]]
tar -xf "$scratch/cache.tar"
CACHE_STATUS=hit bash -euo pipefail -c "$verify" | tee "$scratch/hit"
if grep -q PROBE_COMPILED "$scratch/hit"; then exit 1; fi
mix test
for file in config/config.exs config/test.exs mix.lock mix.exs; do
  previous=$(key)
  echo '# edited' >> "$file"
  git add "$file"
  [[ "$(key)" != "$previous" ]]
done
# An invalid lock must fail even if the archive restored dependencies.
echo '%{}' >mix.lock
if CACHE_STATUS=hit bash -euo pipefail -c "$verify" >"$scratch/lock-error" 2>&1; then exit 1; fi
grep -qi 'lock' "$scratch/lock-error"
cat "$GITHUB_STEP_SUMMARY"

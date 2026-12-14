#!/usr/bin/env bash
# Fixture test for scripts/detect-stack.sh across stacks.
set -u
here=$(cd "$(dirname "$0")" && pwd)
detect="$here/../scripts/detect-stack.sh"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
pass=0; failn=0
expect() { # dir key value
  got=$("$detect" "$tmp/$1" | sed -n "s/^$2=//p")
  if [ "$got" = "$3" ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $1 $2: expected '$3' got '$got'"; fi
}
mk() { mkdir -p "$tmp/$1/$(dirname "$2")"; printf '%s\n' "$3" > "$tmp/$1/$2"; }
mk node-pnpm package.json '{"scripts":{"test":"vitest run","lint":"eslint .","typecheck":"tsc --noEmit","dev":"vite"},"devDependencies":{"vite":"5"}}'
mk node-pnpm pnpm-lock.yaml 'x'
mk py-uv pyproject.toml '[tool.pytest.ini_options]
[tool.ruff]
[tool.mypy]'
mk py-uv uv.lock 'x'
mk go go.mod 'module x'
mk rust Cargo.toml '[package]'
mk ruby Gemfile 'source "https://rubygems.org"'
mk ruby spec/x_spec.rb ''
mk maven pom.xml '<project/>'
mk make Makefile 'test:
	echo ok'
mk make go.mod 'module y'
mk mono package.json '{"scripts":{"test":"turbo test"}}'
mk mono apps/api/pyproject.toml '[project]'
mk mono apps/web/package.json '{}'
mkdir -p "$tmp/empty"
expect node-pnpm stacks node;   expect node-pnpm cmd_test "pnpm run test"; expect node-pnpm cmd_typecheck "pnpm run typecheck"; expect node-pnpm surface web
expect py-uv stacks python;     expect py-uv cmd_test "uv run pytest";     expect py-uv cmd_lint "uv run ruff check ."; expect py-uv cmd_typecheck "uv run mypy ."
expect go stacks go;            expect go cmd_test "go test ./...";        expect go cmd_lint "go vet ./..."
expect rust cmd_lint "cargo clippy -- -D warnings"
expect ruby cmd_test "bundle exec rspec"
expect maven cmd_test "mvn -q test"
expect make cmd_test "make test"; expect make stacks go
expect mono subprojects "apps/api,apps/web"
expect empty stacks unknown;    expect empty cmd_test ""
echo "detect tests: $pass passed, $failn failed"
[ $failn -eq 0 ]

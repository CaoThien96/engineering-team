#!/usr/bin/env bash
# Detect a project's stack and its check commands from manifest files.
# Prints key=value lines. Never assumes a language: unknown stays empty.
# Usage: detect-stack.sh <repo-path>
# Works on bash 3.2 (macOS default).
set -u

root=${1:-.}
if [ ! -d "$root" ]; then
  echo "detect-stack: not a directory: $root" >&2
  exit 1
fi
cd "$root" || exit 1

stacks=""
surface=""
cmd_test="" cmd_lint="" cmd_typecheck="" cmd_build="" cmd_dev=""

add_stack() { case ",$stacks," in *",$1,"*) ;; *) stacks="${stacks:+$stacks,}$1" ;; esac; }
set_if_empty() { # name value
  eval "cur=\${$1}"
  # shellcheck disable=SC2154
  if [ -z "$cur" ] && [ -n "$2" ]; then eval "$1=\$2"; fi
}
has() { [ -e "$1" ]; }
grep_q() { grep -Eqs "$1" "$2"; }

# Read a package.json script by name. Prints the script body or nothing.
pkg_script() {
  if command -v node >/dev/null 2>&1; then
    node -e 'try{const s=(require("./package.json").scripts||{})[process.argv[1]];if(s)process.stdout.write(s)}catch(e){}' "$1"
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json,sys
try:
  s=json.load(open("package.json")).get("scripts",{}).get(sys.argv[1])
  if s: sys.stdout.write(s)
except Exception: pass' "$1"
  else
    sed -n "s/^[[:space:]]*\"$1\"[[:space:]]*:[[:space:]]*\"\(.*\)\"[[:space:]]*,\{0,1\}$/\1/p" package.json | head -1
  fi
}
pkg_dep() { grep_q "\"$1\"[[:space:]]*:" package.json; }

# Make targets win: they are the repo's own one-command entry points.
if has Makefile; then
  grep_q '^test:' Makefile && cmd_test="make test"
  grep_q '^lint:' Makefile && cmd_lint="make lint"
  grep_q '^(typecheck|check-types):' Makefile && cmd_typecheck="make $(grep -Eo '^(typecheck|check-types):' Makefile | head -1 | tr -d :)"
  grep_q '^build:' Makefile && cmd_build="make build"
  grep_q '^(dev|run|serve):' Makefile && cmd_dev="make $(grep -Eo '^(dev|run|serve):' Makefile | head -1 | tr -d :)"
fi

# Node / TypeScript / Bun
if has package.json; then
  add_stack node
  pm=npm
  if has pnpm-lock.yaml; then pm=pnpm; elif has yarn.lock; then pm=yarn; elif has bun.lockb || has bun.lock; then pm=bun; fi
  run() { case $pm in npm) echo "npm run $1";; yarn) echo "yarn $1";; *) echo "$pm run $1";; esac; }
  t=$(pkg_script test)
  case "$t" in ""|*"no test specified"*) ;; *) set_if_empty cmd_test "$(run test)" ;; esac
  for s in lint eslint; do [ -n "$(pkg_script $s)" ] && { set_if_empty cmd_lint "$(run $s)"; break; }; done
  for s in typecheck type-check tsc check-types; do [ -n "$(pkg_script $s)" ] && { set_if_empty cmd_typecheck "$(run $s)"; break; }; done
  if [ -z "$cmd_typecheck" ] && has tsconfig.json; then cmd_typecheck="npx tsc --noEmit"; fi
  [ -n "$(pkg_script build)" ] && set_if_empty cmd_build "$(run build)"
  for s in dev start serve; do [ -n "$(pkg_script $s)" ] && { set_if_empty cmd_dev "$(run $s)"; break; }; done
  if pkg_dep next || pkg_dep vite || pkg_dep react || pkg_dep vue || pkg_dep svelte || pkg_dep "@angular/core" || pkg_dep astro; then set_if_empty surface web
  elif pkg_dep express || pkg_dep fastify || pkg_dep "@nestjs/core" || pkg_dep hono || pkg_dep koa; then set_if_empty surface service
  elif pkg_dep electron; then set_if_empty surface desktop
  elif grep_q '"bin"[[:space:]]*:' package.json; then set_if_empty surface cli
  fi
fi

# Deno
if has deno.json || has deno.jsonc; then
  add_stack deno
  set_if_empty cmd_test "deno test"; set_if_empty cmd_lint "deno lint"; set_if_empty cmd_typecheck "deno check ."
fi

# Python
if has pyproject.toml || has setup.py || has requirements.txt || has Pipfile; then
  add_stack python
  p=""
  if has uv.lock; then p="uv run "; elif has poetry.lock; then p="poetry run "; elif has pdm.lock; then p="pdm run "; elif has Pipfile; then p="pipenv run "; fi
  cfg="pyproject.toml setup.cfg tox.ini pytest.ini requirements.txt requirements-dev.txt"
  any() { for f in $cfg; do grep_q "$1" "$f" && return 0; done; return 1; }
  if has pytest.ini || has conftest.py || any '(\[tool\.pytest|pytest)'; then set_if_empty cmd_test "${p}pytest"
  elif has tests || has test; then set_if_empty cmd_test "${p}python -m unittest discover"; fi
  if has ruff.toml || has .ruff.toml || any '(\[tool\.ruff|ruff)'; then set_if_empty cmd_lint "${p}ruff check ."
  elif has .flake8 || any 'flake8'; then set_if_empty cmd_lint "${p}flake8"; fi
  if has mypy.ini || any '(\[tool\.mypy|mypy)'; then set_if_empty cmd_typecheck "${p}mypy ."
  elif has pyrightconfig.json || any 'pyright'; then set_if_empty cmd_typecheck "${p}pyright"; fi
  if any '(fastapi|flask|django|starlette|aiohttp)'; then
    set_if_empty surface service
    if any 'fastapi'; then set_if_empty cmd_dev "${p}uvicorn <module>:app --reload"; fi
    if has manage.py; then set_if_empty cmd_dev "${p}python manage.py runserver"; set_if_empty cmd_test "${p}python manage.py test"; fi
  elif any '\[project\.scripts\]'; then set_if_empty surface cli
  fi
fi

# Go
if has go.mod; then
  add_stack go
  set_if_empty cmd_test "go test ./..."
  if has .golangci.yml || has .golangci.yaml || has .golangci.toml; then set_if_empty cmd_lint "golangci-lint run"; else set_if_empty cmd_lint "go vet ./..."; fi
  set_if_empty cmd_build "go build ./..."
  has main.go && set_if_empty surface cli
fi

# Rust
if has Cargo.toml; then
  add_stack rust
  set_if_empty cmd_test "cargo test"; set_if_empty cmd_lint "cargo clippy -- -D warnings"; set_if_empty cmd_build "cargo build"
  grep_q '^\[\[bin\]\]' Cargo.toml || has src/main.rs && set_if_empty surface cli
fi

# Ruby
if has Gemfile; then
  add_stack ruby
  if has spec; then set_if_empty cmd_test "bundle exec rspec"; else set_if_empty cmd_test "bundle exec rake test"; fi
  has .rubocop.yml && set_if_empty cmd_lint "bundle exec rubocop"
  if has config/routes.rb; then set_if_empty surface web; set_if_empty cmd_dev "bin/rails server"; fi
fi

# JVM
if has pom.xml; then
  add_stack java-maven
  mvn=mvn; has mvnw && mvn=./mvnw
  set_if_empty cmd_test "$mvn -q test"; set_if_empty cmd_build "$mvn -q -DskipTests package"
fi
if has build.gradle || has build.gradle.kts; then
  add_stack jvm-gradle
  g=gradle; has gradlew && g=./gradlew
  set_if_empty cmd_test "$g test"; set_if_empty cmd_build "$g build -x test"
fi

# PHP
if has composer.json; then
  add_stack php
  if grep_q '"test"[[:space:]]*:' composer.json; then set_if_empty cmd_test "composer test"
  elif has phpunit.xml || has phpunit.xml.dist; then set_if_empty cmd_test "vendor/bin/phpunit"; fi
  { has phpstan.neon || has phpstan.neon.dist; } && set_if_empty cmd_typecheck "vendor/bin/phpstan analyse"
  has artisan && { set_if_empty surface web; set_if_empty cmd_dev "php artisan serve"; }
fi

# .NET
if ls ./*.sln ./*.csproj ./*.fsproj >/dev/null 2>&1; then
  add_stack dotnet
  set_if_empty cmd_test "dotnet test"; set_if_empty cmd_build "dotnet build"
fi

# Elixir
if has mix.exs; then
  add_stack elixir
  set_if_empty cmd_test "mix test"; set_if_empty cmd_lint "mix format --check-formatted"; set_if_empty cmd_build "mix compile --warnings-as-errors"
fi

# Dart / Flutter
if has pubspec.yaml; then
  if grep_q 'flutter:' pubspec.yaml; then add_stack flutter; set_if_empty cmd_test "flutter test"; set_if_empty cmd_lint "flutter analyze"; set_if_empty surface mobile
  else add_stack dart; set_if_empty cmd_test "dart test"; set_if_empty cmd_lint "dart analyze"; fi
fi

# Swift
if has Package.swift; then
  add_stack swift
  set_if_empty cmd_test "swift test"; set_if_empty cmd_build "swift build"
fi

# Sub-projects (monorepos): manifests one or two levels down.
subprojects=""
for f in $(find . -mindepth 2 -maxdepth 3 \( -name node_modules -o -name .git -o -name vendor -o -name .venv -o -name target -o -name dist \) -prune -o \
    \( -name package.json -o -name pyproject.toml -o -name go.mod -o -name Cargo.toml -o -name Gemfile -o -name pom.xml -o -name composer.json -o -name mix.exs -o -name pubspec.yaml \) -print 2>/dev/null | sort); do
  d=$(dirname "$f"); d=${d#./}
  case ",$subprojects," in *",$d,"*) ;; *) subprojects="${subprojects:+$subprojects,}$d" ;; esac
done

infra=""
for f in Dockerfile docker-compose.yml compose.yaml terraform k8s helm migrations db/migrate prisma/migrations alembic; do
  has "$f" && infra="${infra:+$infra,}$f"
done
if [ -z "$infra" ] && ls ./*.tf >/dev/null 2>&1; then infra="terraform"; fi

[ -z "$stacks" ] && stacks=unknown
[ -z "$surface" ] && surface=library

echo "stacks=$stacks"
echo "surface=$surface"
echo "cmd_lint=$cmd_lint"
echo "cmd_typecheck=$cmd_typecheck"
echo "cmd_test=$cmd_test"
echo "cmd_build=$cmd_build"
echo "cmd_dev=$cmd_dev"
echo "subprojects=$subprojects"
echo "infra=$infra"

#!/usr/bin/env bash
# Start a new project from scratch with the engineering team installed from the first commit.
# Usage: new-project.sh <name> [--stack node|python|go|rust|ruby|java|none] [--dir <parent>] [--risk low|medium|high]
#                       [--owner LOGIN] [--no-commit]
#   --stack   minimal walking-skeleton with one passing test. Omitted or "none": docs and config only,
#             no language is assumed.
#   --dir     parent directory for the new project (default: current directory)
#   --owner   your GitHub login: .github/CODEOWNERS and github_owner
#   --no-commit  leave everything uncommitted
# Creates <parent>/<name>: git repo on main with a short docs/intent.md (half a page: who, top 3 features,
# done means), docs/plan.md whose unit 1 is the walking skeleton, docs/prototypes.md, docs/spec.md (written
# later, only for what the prototypes keep), docs/decisions.tsv, .engineering/ via onboard-project.sh,
# the eng-checks CI workflow and the pre-commit hook. Order: intent approved -> agent restates it ->
# walking skeleton with check.sh and the verify skill -> prototypes -> short spec -> features.
# shellcheck disable=SC2016
set -eu
src=$0
while [ -L "$src" ]; do l=$(readlink "$src"); case $l in /*) src=$l ;; *) src=$(dirname "$src")/$l ;; esac; done
kit=$(cd "$(dirname "$src")/.." && pwd)
name="" stack=none parent=$PWD risk="" owner="" commit=1
while [ $# -gt 0 ]; do
  case $1 in
    --stack) stack=${2:-}; shift 2 ;;
    --dir) parent=${2:-}; shift 2 ;;
    --risk) risk=${2:-}; shift 2 ;;
    --owner) owner=${2:-}; shift 2 ;;
    --no-commit) commit=0; shift ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    -*) echo "unknown option $1" >&2; exit 64 ;;
    *) name=$1; shift ;;
  esac
done
[ -n "$name" ] || { echo "usage: new-project.sh <name> [--stack ...] [--dir <parent>]" >&2; exit 64; }
case $name in [a-z0-9]*) ;; *) echo "name must start with a lowercase letter or digit" >&2; exit 64 ;; esac
case $name in *[!a-z0-9._-]*) echo "name may only use a-z 0-9 . _ -" >&2; exit 64 ;; esac
case $stack in node|python|go|rust|ruby|java|none) ;; *) echo "--stack must be node, python, go, rust, ruby, java or none" >&2; exit 64 ;; esac
case $risk in ""|low|medium|high) ;; *) echo "--risk must be low, medium or high" >&2; exit 64 ;; esac
[ -d "$parent" ] || { echo "parent directory not found: $parent" >&2; exit 66; }
repo="$(cd "$parent" && pwd)/$name"
if [ -e "$repo" ] && [ -n "$(ls -A "$repo" 2>/dev/null)" ]; then echo "refusing: $repo exists and is not empty" >&2; exit 73; fi
today=$(date +%Y-%m-%d)
log() { printf '  %-8s %s\n' "$1" "$2"; }

echo "Creating $name ($stack) in $repo"
mkdir -p "$repo/docs"
cd "$repo"
if ! git init -q -b main 2>/dev/null; then git init -q; git symbolic-ref HEAD refs/heads/main; fi
log git "initialised on main"

# ---- skeleton: only for a named stack ----
ignore='.env
.env.*
!.env.example
'
case $stack in
  node)
    mkdir -p src test
    cat > package.json <<JSON
{
  "name": "$name",
  "version": "0.0.0",
  "private": true,
  "scripts": {
    "test": "node --test",
    "lint": "node --check src/index.js && node --check test/index.test.js"
  }
}
JSON
    printf '%s\n' "'use strict';" '' '// Walking skeleton: the smallest thing the test and the verify loop can exercise.' 'function ping() { return "pong"; }' '' 'module.exports = { ping };' > src/index.js
    printf '%s\n' "'use strict';" "const test = require('node:test');" "const assert = require('node:assert');" "const { ping } = require('../src/index.js');" '' "test('ping answers pong', () => { assert.strictEqual(ping(), 'pong'); });" > test/index.test.js
    ignore="${ignore}node_modules/
" ;;
  python)
    mkdir -p app tests
    cat > pyproject.toml <<TOML
[project]
name = "$name"
version = "0.0.0"
requires-python = ">=3.9"

[tool.pytest.ini_options]
pythonpath = ["."]
testpaths = ["tests"]
TOML
    printf '%s\n' '"""Walking skeleton: the smallest thing the test and the verify loop can exercise."""' '' '' 'def ping() -> str:' '    return "pong"' > app/__init__.py
    printf '%s\n' 'from app import ping' '' '' 'def test_ping_answers_pong():' '    assert ping() == "pong"' > tests/test_app.py
    ignore="${ignore}__pycache__/
.pytest_cache/
.venv/
" ;;
  go)
    printf 'module %s\n\ngo 1.21\n' "$name" > go.mod
    printf '%s\n' '// Package app is the walking skeleton: the smallest thing the test and the verify loop can exercise.' 'package app' '' '// Ping answers pong.' 'func Ping() string { return "pong" }' > app.go
    printf '%s\n' 'package app' '' 'import "testing"' '' 'func TestPing(t *testing.T) {' '	if got := Ping(); got != "pong" {' '		t.Fatalf("Ping() = %q, want pong", got)' '	}' '}' > app_test.go ;;
  rust)
    mkdir -p src
    printf '[package]\nname = "%s"\nversion = "0.0.0"\nedition = "2021"\n' "$name" > Cargo.toml
    printf '%s\n' '//! Walking skeleton: the smallest thing the test and the verify loop can exercise.' '' 'pub fn ping() -> &'"'"'static str {' '    "pong"' '}' '' '#[cfg(test)]' 'mod tests {' '    use super::*;' '' '    #[test]' '    fn ping_answers_pong() {' '        assert_eq!(ping(), "pong");' '    }' '}' > src/lib.rs
    ignore="${ignore}target/
" ;;
  ruby)
    mkdir -p lib spec
    printf '%s\n' "source 'https://rubygems.org'" '' "gem 'rspec'" > Gemfile
    printf '%s\n' '# Walking skeleton: the smallest thing the test and the verify loop can exercise.' 'module App' '  def self.ping = "pong"' 'end' > lib/app.rb
    printf '%s\n' "require_relative '../lib/app'" '' 'RSpec.describe App do' '  it "answers pong" do' '    expect(App.ping).to eq("pong")' '  end' 'end' > spec/app_spec.rb
    ignore="${ignore}.bundle/
vendor/bundle/
" ;;
  java)
    d=src/main/java/app; t=src/test/java/app; mkdir -p "$d" "$t"
    cat > pom.xml <<POM
<project xmlns="http://maven.apache.org/POM/4.0.0">
  <modelVersion>4.0.0</modelVersion>
  <groupId>com.example</groupId>
  <artifactId>$name</artifactId>
  <version>0.0.0</version>
  <properties>
    <maven.compiler.release>17</maven.compiler.release>
    <project.build.sourceEncoding>UTF-8</project.build.sourceEncoding>
  </properties>
  <dependencies>
    <dependency>
      <groupId>org.junit.jupiter</groupId>
      <artifactId>junit-jupiter</artifactId>
      <version>5.10.2</version>
      <scope>test</scope>
    </dependency>
  </dependencies>
  <build>
    <plugins>
      <plugin>
        <artifactId>maven-surefire-plugin</artifactId>
        <version>3.2.5</version>
      </plugin>
    </plugins>
  </build>
</project>
POM
    printf '%s\n' 'package app;' '' '/** Walking skeleton: the smallest thing the test and the verify loop can exercise. */' 'public final class App {' '    private App() {}' '' '    public static String ping() { return "pong"; }' '}' > "$d/App.java"
    printf '%s\n' 'package app;' '' 'import static org.junit.jupiter.api.Assertions.assertEquals;' '' 'import org.junit.jupiter.api.Test;' '' 'class AppTest {' '    @Test' '    void pingAnswersPong() { assertEquals("pong", App.ping()); }' '}' > "$t/AppTest.java"
    ignore="${ignore}target/
" ;;
  none) ;;
esac
printf '%s' "$ignore" > .gitignore
if [ "$stack" = none ]; then log skeleton "none (docs and config only; stack not chosen)"; else log skeleton "$stack (one passing test)"; fi

# ---- stage artifacts: short intent first, skeleton before features, spec after prototypes ----
draft() { # template dest note
  awk -v note="$3" -v n="$name" -v d="$today" 'NR==1{sub(/<name>/, n); print; print ""; print "Status: draft. " note; next} {sub(/<YYYY-MM-DD>/, d); print}' "$kit/templates/$1" > "$2"
}
draft intent-greenfield.md docs/intent.md "Not approved. Replace this line with \"Status: proposed\" when it is ready; merging it is the approval."
draft spec.md docs/spec.md "Not started. Written after the walking skeleton and the prototypes, only for what is kept. Needs approval (H2) only when it marks a risk class or the project is risk_tier high."
sed -i.bak "1s|.*|# Spec: $name|" docs/spec.md && rm -f docs/spec.md.bak
draft plan-greenfield.md docs/plan.md "Unit 1 (walking skeleton) is ready to build once intent.md is approved."
cp "$kit/templates/prototypes.md" docs/prototypes.md
stack_line="Stack: not chosen yet. Decide it with the human before the skeleton and log it in docs/decisions.tsv."
[ "$stack" = none ] || stack_line="Stack: $stack (skeleton scaffolded; log any change in docs/decisions.tsv)."
awk -v s="$stack_line" '/^## Constraints/{print; getline; print s; print "<Deadlines, budget, hosting, compliance.>"; next} {print}' docs/intent.md > docs/intent.tmp && mv docs/intent.tmp docs/intent.md
{
  cat "$kit/templates/decisions.tsv"
  if [ "$stack" = none ]; then printf '%s\t0-intent\tProject started with no stack\tNo language assumed; chosen before the walking skeleton\tscaffold\topen\n' "$today"
  else printf '%s\t0-intent\tStack %s with the smallest skeleton\tScaffold default; revisit after the skeleton\tscaffold\topen\n' "$today" "$stack"; fi
} > docs/decisions.tsv
cat > README.md <<README
# $name

New project scaffolded $today with the engineering team (GitHub-first, driven from Grok Bot chat).

1. Push this repo to GitHub, then \`eng-github --apply\` (branch protection, CODEOWNERS).
2. Eng BA writes docs/intent.md with you (half a page) and opens a PR with only that file. Merging it is your approval.
3. The agent restates the goal in its own words; you confirm in chat.
4. Walking skeleton first (docs/plan.md unit 1): \`.engineering/check.sh\` and the verify skill work before any feature.
5. Open questions become throwaway prototypes (docs/prototypes.md); docs/spec.md only keeps what they proved.

Checks: \`.engineering/check.sh\`
README
log docs "docs/intent.md (short), plan.md (skeleton first), prototypes.md, spec.md (later), decisions.tsv, README.md"

# ---- team: reuse the onboarding script ----
onb=("$kit/scripts/onboard-project.sh" "$repo" --name "$name")
[ -z "$risk" ] || onb+=(--risk "$risk")
[ -z "$owner" ] || onb+=(--owner "$owner")
"${onb[@]}" | sed 's/^/  | /'

# ---- greenfield flags in project.yaml ----
P=.engineering/project.yaml
awk '/^risk_tier:/{print; print "phase: greenfield          # the human sets \"active\" once the walking skeleton PR is merged"; next} {print}' "$P" > "$P.tmp" && mv "$P.tmp" "$P"
log config ".engineering/project.yaml (phase: greenfield, gates.intent_approval)"

# ---- check, then first commit ----
echo
echo "Running .engineering/check.sh"
chklog=$(mktemp)
if .engineering/check.sh > "$chklog" 2>&1; then chk=PASS; else chk="FAIL (toolchain missing or skeleton broken; fix before building features)"; fi
sed 's/^/  | /' "$chklog"; rm -f "$chklog"
if [ $commit -eq 1 ]; then
  git add -A
  idopt=()
  if [ -z "$(git config user.email 2>/dev/null || true)" ]; then idopt=(-c user.name="eng-new" -c user.email="eng-new@localhost"); fi
  git "${idopt[@]+"${idopt[@]}"}" commit -q -m "Scaffold $name with the engineering team" && log commit "first commit on main ($(git rev-parse --short HEAD))"
fi
echo
echo "Project:  $repo"
echo "Check:    $chk"
echo "Next:     create the GitHub repo, push main, run eng-github --apply yourself, then ask Eng BA in Grok Bot chat"
echo "          to write docs/intent.md with you. It opens a PR with only that file; merging it is your approval."

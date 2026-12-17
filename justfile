# chezstro-jvb
# Project task runner. Bare `just` lists recipes.

set shell := ["bash", "-euo", "pipefail", "-c"]

chezstro := justfile_directory() / "bin/chezstro"
example := "examples/blog"
docs := "docs" # chezstro-vcg.2

# List available recipes
[default]
[private]
default:
    @just --list --unsorted

# Serve a site with rebuild-on-save and live reload (e.g. `just dev examples/blog --port 4000`)
[group('dev')]
dev site=example *args:
    {{ chezstro }} dev {{ site }} {{ args }}

# Serve an already-built site's dist/
[group('dev')]
preview site=example *args:
    {{ chezstro }} preview {{ site }} {{ args }}

# chezstro-r4d.2
# Create a project (e.g. `just new my-site --template docs -y`)
[group('dev')]
new dir *args:
    {{ chezstro }} new {{ dir }} {{ args }}

# chezstro-r4d.7
# Show versions, the install location and a site's settings
[group('dev')]
info site=example:
    {{ chezstro }} info {{ site }}

# List a site's routes
[group('dev')]
routes site=example:
    {{ chezstro }} routes {{ site }}

# Build a site into its dist/ directory
[group('build')]
build site=example:
    {{ chezstro }} build {{ site }}

# chezstro-vcg.2
# Serve the documentation site with live reload
[group('docs')]
docs-dev *args:
    {{ chezstro }} dev {{ docs }} {{ args }}

# chezstro-vcg.2
# Build the documentation site into docs/dist
[group('docs')]
docs-build: (build docs)

# chezstro-vcg.2
# Audit the documentation site: broken links, anchors, alt text
[group('docs')]
docs-check: (check-site docs)

# Run the test suite (filter by group, e.g. `just test markdown`)
[group('verify')]
test *args:
    chez -q --libdirs lib --script tests/run.ss {{ args }}

# Compile all libraries (warnings fail) and syntax-check client JS
[group('verify')]
lint:
    chez -q --libdirs lib --script scripts/lint.ss
    if command -v node >/dev/null; then node --check examples/blog/src/islands/Counter.js; fi

# Audit a site: broken links, missing anchors, alt text (writes no output)
[group('verify')]
check-site site=example:
    {{ chezstro }} check {{ site }}

# Everything CI runs, in order
[group('verify')]
check: lint test check-site docs-check build # chezstro-vcg.2

# chezstro-i45
# Install the showcase's npm packages and make its .env (a random backstage password)
[group('showcase')]
showcase-install:
    cd examples/showcase && npm ci
    cd examples/showcase && if [ ! -f .env ]; then pw=$(LC_ALL=C tr -dc 'a-z0-9' < /dev/urandom | head -c 20); sed "s/^BACKSTAGE_PASSWORD=.*/BACKSTAGE_PASSWORD=$pw/" .env.example > .env; echo "backstage password (in examples/showcase/.env): $pw"; fi

# chezstro-i45
# Serve the showcase with live reload (after showcase-install)
[group('showcase')]
showcase *args:
    {{ chezstro }} dev examples/showcase {{ args }}

# chezstro-i45
# Audit and build the showcase (after showcase-install)
[group('showcase')]
showcase-check: (check-site "examples/showcase") (build "examples/showcase")

# chezstro-i45
# Render the showcase's ticket email through the Container API
[group('showcase')]
showcase-email:
    cd examples/showcase && chez -q --libdirs {{ justfile_directory() }}/lib --script tools/ticket-email.ss

# Remove build artifacts (keeps sources and local state)
[group('clean')]
clean:
    rm -rf examples/blog/dist templates/*/dist tests/.tmp # chezstro-r4d.1
    rm -rf docs/dist # chezstro-vcg.2
    rm -rf examples/showcase/dist examples/showcase/ticket-email.html # chezstro-i45

# chezstro-7n4
# Remove build artifacts AND the caches (and the showcase's node_modules)
[confirm('Delete the caches too (images are re-encoded on the next build) and the showcase node_modules?')]
[group('clean')]
clean-all: clean
    rm -rf examples/blog/.chezstro-cache templates/*/.chezstro-cache # chezstro-r4d.1
    rm -rf docs/.chezstro-cache # chezstro-vcg.2
    rm -rf examples/showcase/.chezstro-cache examples/showcase/node_modules # chezstro-i45

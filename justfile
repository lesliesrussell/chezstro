# chezstro-jvb
# Project task runner. Bare `just` lists recipes.

set shell := ["bash", "-euo", "pipefail", "-c"]

chezstro := justfile_directory() / "bin/chezstro"
example := "examples/blog"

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
check: lint test check-site build

# Remove build artifacts (keeps sources and local state)
[group('clean')]
clean:
    rm -rf examples/blog/dist templates/*/dist tests/.tmp # chezstro-r4d.1

# chezstro-7n4
# Remove build artifacts AND the processed-image cache
[confirm('Delete the image cache too (images are re-encoded on the next build)?')]
[group('clean')]
clean-all: clean
    rm -rf examples/blog/.chezstro-cache templates/*/.chezstro-cache # chezstro-r4d.1

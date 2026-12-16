---
title: Creating a project
description: Templates, options, and chezstro add.
section: Start here
order: 2
---
`chezstro new` asks where the project should go, which template to start
from, and whether to run `git init`. Pass options to skip the questions; with
no terminal attached it uses the defaults.

| Template | What you get |
|---|---|
| `basics` (default) | A welcome page that tours the project: where things live, the commands, next steps with code, links to Scheme docs |
| `blog` | `examples/blog`: collections, tags, pagination, RSS, an island, i18n, view transitions |
| `docs` | Docs from a Markdown collection: sectioned sidebar, "on this page", previous/next |
| `minimal` | One page |
| `ssr` | `(output . server)`: a cookie-backed form, a JSON endpoint, one prerendered page |

```sh
chezstro new my-site --template docs --git -y
chezstro new my-site --template ada/site-template        # GitHub repo (main branch)
chezstro new my-site --template ada/mono/sites/blog#v2   # sub directory at a ref
chezstro new my-site --template gitlab:ada/site          # also bitbucket:, https://, git@, file://
chezstro new my-site --template ../another-site          # any local chezstro project
chezstro new my-site --dry-run                           # list the files, write nothing
```

| Option | |
|---|---|
| `--template <t>` | a built-in name, a directory, or a git repository (cloned with `git clone --depth 1`) |
| `--title <s>` | the `title` in `chezstro.config.ss` (default: from the directory name) |
| `--git` / `--no-git` | `git init` plus a first commit. With `-y` the default is yes, unless the directory is already inside a git repository |
| `-y`, `--yes` | accept every default |
| `--dry-run` | print the plan |
| `--no-ai` | skip `AGENTS.md` |

The copy leaves out `dist/`, caches, `.git`, symbolic links (they are listed,
never followed) and dotfiles other than `.gitignore` and `.dockerignore`.
Remember that a template's pages are Scheme code that runs when you build, so
only use templates you trust. A `a/b` path whose `a/` exists locally is never
fetched from GitHub. It writes a `README.md` (unless the template has one), a
`.gitignore`, and an `AGENTS.md` that explains the project to coding agents.
`--add <name>` (repeatable) runs `chezstro add` on the new project.

## `chezstro add`

`chezstro add <name>... [dir]` edits `chezstro.config.ss` in place. It keeps
your comments and layout, and running it twice changes nothing. It reads the
file with Chez's own reader, so brackets, `#;` and `#| |#` comments are
understood, and it checks that the change took before writing.

| Name | Adds |
|---|---|
| `sitemap` | `"sitemap"` to `integrations` (it needs `site` to be set) |
| `react`, `preact`, `vue`, `svelte`, `solid` | the framework's packages to `import-map`, served from esm.sh, for [framework islands](../framework-islands/) |
| `src/integrations/x.ss` | a local integration file to `integrations` |

Import-map entries you have already pointed somewhere else are left alone.

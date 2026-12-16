---
title: Content collections
description: Typed collections of Markdown entries.
section: Guides
order: 6
---
A collection is a directory under `src/content/<name>/` holding Markdown
(`.md`, `.mdx`, `.mdoc`) files with frontmatter, or `.ss` files that each hold one
alist.

## Schemas

Schemas in `src/content/config.ss` check every entry's fields and fill in
defaults. A schema is optional: a collection without one isn't checked. A build fails with the file and field when content doesn't match.

```scheme title="src/content/config.ss"
(define-collection blog
  (title string)
  (date date)
  (description string "")
  (tags (list string) '())
  (draft boolean #f))
```

A field is `(name type)`, or `(name type default)` when it may be left out.
Types: `string`, `number`, `integer`, `boolean`, `date`, `symbol`, `any`,
`list` and `(list T)`.

## Entries

An entry's id is its path inside the collection without the extension
(`fr/hello`), and its slug is the id unless the frontmatter sets `slug:`.
Files whose names start with `_` are skipped.

## Reading entries

| Call | Gives |
|---|---|
| `(get-collection "blog")` | every entry (drafts only in dev) |
| `(get-collection "blog" pred)` | the entries `pred` accepts |
| `(get-entry "blog" "hello-world")` | one entry, by id or slug |
| `(get-entry ref)`, `(get-entries refs)` | the entries [references](#references) point at |
| `(entry-ref e 'title)` | a frontmatter field |
| `(entry-slug e)`, `(entry-id e)` | its URL slug and file id |
| `(render-entry e)` | its body as SXML |
| `(entry-headings e)` | its headings, for a table of contents |
| `(entry-draft? e)` | whether it is a [draft](../drafts/) |

```scheme
(define posts (sort-by 'date (get-collection "blog") string>?))
`(ul ,@(map (lambda (p) `(li (a (@ (href ,(href (string-append "/blog/" (entry-slug p) "/"))))
                               ,(entry-ref p 'title))))
            posts))
```

## Loaders

A collection doesn't have to live in `src/content/`. Give it a loader:

```scheme title="src/content/config.ss"
;; files matching a pattern, from the project root
(define-collection posts
  (loader (glob "data/posts/**/*.{md,mdx}"))
  (title string)
  (author (reference authors)))

;; one file holding every entry: a JSON array of objects with an "id",
;; a JSON object keyed by id, or the same as one Scheme datum (.ss)
(define-collection authors
  (loader (file "data/authors.json"))
  (name string))

;; any procedure returning a list of records with an id
(define-collection releases
  (loader (lambda () (fetch-json "https://example.com/releases.json"))
          (max-age . 3600))
  (title string))
```

- **`glob`** loads `.md`, `.mdx`, `.mdoc`, `.ss` and `.json` files. Patterns use `*`,
  `**`, `?` and `{a,b}`. An entry's id is its path below the pattern's
  fixed directories (`data/posts/`), without the extension.
- **`file`** takes one `.json` or `.ss` file.
- **A procedure** is called on every build. With `(max-age . seconds)`, its
  result is kept in `.chezstro-cache/content/` and reused until it is that
  old. The cache is used by every command, not only `dev`, and is keyed by
  the collection's name: after changing the loader, delete
  `.chezstro-cache/content/<name>.ss` (or run `just clean-all`). Options
  are data, not code: write `(max-age . 3600)`, not `(* 60 60)`.
- A record's `body` field, if it has one, is the entry's Markdown.

Ids must be unique within a collection, including in `src/content/`
collections (`a.md` beside `a.ss` is an error). Paths are relative to the
project root. Hidden files and folders, `node_modules`, `_`-prefixed files,
symbolic links and the output directory are skipped. `chezstro dev` also
watches the directories and files that `glob` and `file` read. A field
can't be called `loader`: that name starts the loader clause.

`(fetch-text url)` and `(fetch-json url)` fetch a URL with `curl`, failing on
HTTP errors.

## Live collections

A live collection is loaded per request, in pages rendered
[on demand](../on-demand-rendering/), never at build time: stock, prices,
anything that changes between builds. Give it a `live-loader`:

```scheme title="src/content/config.ss"
(define-collection products
  (loader (live-loader
            ;; the whole collection: records with an id; filter is what the
            ;; page passes, #f when it passes nothing
            (lambda (filter)
              (fetch-json (if filter
                              (string-append "https://shop.example/api/products?tag=" (url-encode filter))
                              "https://shop.example/api/products")))
            ;; optional: one record by id, or #f (fetch-json raises on a 404;
            ;; this guard takes any failure, an outage too, for "missing")
            (lambda (id)
              (guard (e [#t #f])
                (fetch-json (string-append "https://shop.example/api/products/" (url-encode id)))))))
  (title string)
  (price number))
```

```scheme title="src/pages/shop/[id].ss"
(define prerender #f)
(define product (get-live-entry 'products (param 'id)))
(if (not product)
    (response "no such product" 404 '())
    `(h1 ,(entry-ref product 'title)))
```

- **`(get-live-collection 'products)`**, or `(get-live-collection 'products
  filter)`: the entries, checked against the fields like any collection's.
  The filter is any value, for the loader (not a predicate, as
  `get-collection` takes); a loader procedure that takes no argument is
  called without it. Drafts are hidden as in other collections.
- **`(get-live-entry 'products id)`**: the entry from the second procedure,
  or found in the whole collection when there's none; `#f` if missing.
- Each call runs once per request: the same call again in that request,
  from a layout or component, reuses the answer. A middleware rewrite
  (`next "/path"`) is a request of its own.
- A `(reference products)` field may point at a live entry: it isn't
  checked at build time, and `get-entry` loads it per request.
- In a prerendered page they're an error, and so is `get-collection` on a
  live collection. A loader that fails raises its error: catch it with
  `guard` to show something else.

## References

A field of type `(reference authors)` holds the id or slug of an entry in
`authors`; `(list (reference posts))` holds several. The build fails if a
reference points at an entry that doesn't exist, or at a draft that the
build leaves out. A reference printed straight into a page shows as
`#<reference authors/ada>`: follow it first. Follow them with
`get-entry` and `get-entries`:

```scheme
(define post (get-entry "posts" "hello"))
(entry-ref (get-entry (entry-ref post 'author)) 'name)   ; "Ada"
(map entry-id (get-entries (entry-ref post 'related)))
```

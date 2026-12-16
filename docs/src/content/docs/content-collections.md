---
title: Content collections
description: Typed collections of Markdown entries.
section: Guides
order: 5
---
A collection is a directory under `src/content/<name>/` holding Markdown
(`.md`, `.mdx`) files with frontmatter, or `.ss` files that each hold one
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

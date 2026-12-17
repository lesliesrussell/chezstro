---
title: Scheme islands
description: Islands written in Scheme, rendered on the server by chezstro and hydrated in the browser by chez-wasm.
section: Guides
order: 11.5
---
An island can be written in Scheme. The server renders it with Chez, as it
renders your pages, and the browser runs the same file with
[chez-wasm](#chez-wasm), Chez Scheme compiled to WebAssembly. The server
render needs no Node.js.

```scheme title="src/islands/Counter.ss"
;; the HTML: on the server, and in the browser when it renders it
(define (render props)
  `(div (@ (class "counter"))
     (button (@ (type "button")) "+")
     (output ,(prop props 'start 0))))

;; the behaviour: in the browser only
(define (mount root props)
  (let ([count (prop props 'start 0)]
        [out (dom-query root "output")])
    (dom-on (dom-query root "button") "click"
      (lambda (event)
        (set! count (+ count 1))
        (dom-text! out (number->string count))))))
```

```scheme title="src/pages/index.ss"
`(main
   (island (@ (component "Counter") (framework "scheme") (client "visible")
              (props ((start . 5))))))
```

The `client` directives work as for every island: `load`, `idle`,
`visible`, `media` and `only`. With no `client`, the island is HTML only:
it's rendered on the server, and the page gets no JavaScript and no
WebAssembly.

| `client` | Server | Browser |
|---|---|---|
| none | `render` | nothing |
| `load`, `idle`, `visible`, `media` | `render` | `mount`, on the server's HTML |
| `only` | the island's children, if any | `render`, then `mount` |

## The island file

`src/islands/<Name>.ss` defines `render`, `mount` or both. The name is
letters, digits, `-` and `_`, and `component` gives it exactly as the file
is named. Its other definitions are its own: two islands can both define
`helper`, and nothing an island defines or `set!`s reaches your pages or
other islands on the server. Process-wide state, such as parameters
like `print-radix` and the random seed, is still shared.

- **`(render props)`** returns SXML, as a page does. It runs on the server
  and, for `(client "only")` islands, in the browser. Keep it to plain
  Scheme: the DOM helpers below don't exist on the server.
- **`(mount root props)`** runs in the browser. `root` is the island's
  element and `props` its props. It may return a procedure, which runs
  when the island is unmounted (a hot reload in `chezstro dev` does this).

Props are an alist of Scheme data: strings, numbers, symbols, booleans,
characters, lists and vectors. They're written into the page as Scheme and
read back in the browser, so a symbol stays a symbol and `1/3` stays exact.
`(prop props 'key [default])` reads one, on both sides.

## In the browser

Islands run in Chez Scheme's Petite runtime, with Chez's procedures
(`format`, hashtables, string ports, `call/cc` and the rest) and these
helpers:

| Helper | |
|---|---|
| `(dom-query node selector)` | the first match, or `#f` |
| `(dom-query-all node selector)` | every match, as a list |
| `(dom-text node)`, `(dom-text! node string)` | `textContent` |
| `(dom-value node)`, `(dom-value! node string)` | an input's `value` |
| `(dom-attr node name)`, `(dom-attr! node name value)` | an attribute; `#f` removes it |
| `(dom-get node name)`, `(dom-set! node name string)` | any property, as a string |
| `(dom-on node event proc)` | a listener; `proc` gets the event. Those added while the island mounts go when it unmounts |
| `(dom-off subscription)` | removes one |
| `(dom-render! node sxml)` | replaces `node`'s content with SXML, escaped as the server escapes it |
| `(sxml->html sxml)` | the HTML string |

For anything else, chez-wasm's own `js-get`, `js-set!`, `js-call`,
`js-await` and `js-listen` reach every JavaScript object.

Because `render` works in the browser too, a `mount` can draw new state
with the procedures the server used:

```scheme
(define (card act) `(h3 ,(prop act 'name)))

(define (render props) `(div (@ (class "slot")) ,(card (car (prop props 'acts)))))

(define (mount root props)
  (let ([slot (dom-query root ".slot")] [acts (list->vector (prop props 'acts))])
    (dom-on root "click"
      (lambda (event)
        (dom-render! slot (card (vector-ref acts (random (vector-length acts)))))))))
```

## chez-wasm

Hydrating a Scheme island needs chez-wasm when the site builds. chezstro
looks for it as its release archive lays it out:

```text
<prefix>/bin/chez-wasm
<prefix>/share/chez-wasm/kernel.wasm petite.boot scheme.boot runtime.js ffi.ss
```

Put its `bin/` on your `PATH`, or set `CHEZSTRO_CHEZ_WASM` to the prefix.
`chezstro info` shows which one it found. A site whose Scheme islands are
all HTML only builds without it, unless it has pages rendered on demand:
those may hydrate any island, so the build compiles them all.

The build compiles each island with chez-wasm's own compiler (in
`.chezstro-cache/scheme-islands/`, so an unchanged island isn't compiled
again) and writes:

| File | |
|---|---|
| `_islands/<Name>.<hash>.pb` | the compiled island, a few KB |
| `_islands/<Name>.js` | what the island runtime imports: the module's URL |
| `_chezstro/scheme/` | the WebAssembly kernel, Petite's boot file, chez-wasm's loader and chezstro's island runtime |
| `_chezstro/frameworks/scheme.js` | the adapter that boots them |

The runtime's file names change with their content, so they can be cached
for good. A page boots one Petite session when its first Scheme island
hydrates, and every Scheme island on the page shares it. The first visit
downloads about 1.7 MB with Brotli, most of it Petite's boot file. Booting
takes about a tenth of a second, and each island's module loads in a few
milliseconds.

## Content-Security-Policy

WebAssembly compiles only where the policy allows `'wasm-unsafe-eval'`.
With [`(csp . #t)`](/docs/content-security-policy/), chezstro adds it to the
pages that hydrate a Scheme island, and to no others.

## Limits

- An island is one file. Share code between islands by copying it for now.
- Under a policy, a Scheme island inside a [server island](/docs/server-islands/)
  can't hydrate: its HTML arrives after the page's policy was written, so the
  policy doesn't allow WebAssembly.

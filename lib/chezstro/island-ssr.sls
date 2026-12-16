#!chezscheme
;; chezstro-2tg.1
;; Framework islands rendered on the server, as Astro does: a Node process
;; (one per build, started on first use) imports src/islands/<Name>.js and
;; renders it with the framework's own server renderer. The answer goes
;; into the page, and the browser hydrates it.
(library (chezstro island-ssr)
  (export render-framework-island reset-island-ssr! ssr-frameworks island-ssr-script)
  (import (chezscheme) (chezstro util) (chezstro json) (chezstro context))

  (define ssr-frameworks '("react" "preact" "vue"))

  (define island-ssr-script
    "// chezstro framework-island renderer: one JSON request per line on stdin,
// one JSON answer per line on stdout. Started by chezstro; exits on EOF.
import { pathToFileURL } from 'node:url';
import { createInterface } from 'node:readline';
import { statSync } from 'node:fs';

// stdout is the protocol: what components log goes to stderr
for (const k of ['log', 'info', 'debug', 'warn']) console[k] = (...a) => console.error(...a);

const load = async (name) => {
  try { return await import(name); }
  catch (e) {
    if (e && e.code === 'ERR_MODULE_NOT_FOUND') {
      const err = new Error(`can't find the package ${name}: install it in the project (npm install ${name.split('/')[0]})`);
      err.missing = true;
      throw err;
    }
    throw e;
  }
};

const servers = {
  async react(C, props) {
    const { createElement } = await load('react');
    const { renderToString } = await load('react-dom/server');
    return renderToString(createElement(C, props));
  },
  async preact(C, props) {
    const { h } = await load('preact');
    const mod = await load('preact-render-to-string');
    return (mod.renderToString || mod.default)(h(C, props));
  },
  async vue(C, props) {
    const { createSSRApp } = await load('vue');
    const { renderToString } = await load('vue/server-renderer');
    return renderToString(createSSRApp(C, props));
  },
};

// a missing package by name; otherwise the message and the top of the stack
function explain(e) {
  if (e && e.missing) return e.message;
  const msg = String((e && e.message) || e);
  const pkg = e && e.code === 'ERR_MODULE_NOT_FOUND' && /Cannot find package '([^']+)'/.exec(msg);
  if (pkg) {
    const name = pkg[1].startsWith('@') ? pkg[1].split('/').slice(0, 2).join('/') : pkg[1].split('/')[0];
    return `can't find the package ${name}: install it in the project (npm install ${name})`;
  }
  const stack = String((e && e.stack) || msg).split('\\n');
  return stack.slice(0, 6).join('\\n') + (stack.length > 6 ? '\\n    ...' : '');
}

const rl = createInterface({ input: process.stdin, crlfDelay: Infinity });
for await (const line of rl) {
  let out;
  try {
    const { file, framework, props } = JSON.parse(line);
    const render = servers[framework];
    if (!render) throw new Error(`no server renderer for ${framework}`);
    // a changed file is imported afresh
    const mod = await import(pathToFileURL(file).href + '?v=' + statSync(file).mtimeMs);
    if (typeof mod.default === 'undefined') throw new Error('the module has no default export');
    out = { html: await render(mod.default, props || {}) };
  } catch (e) {
    out = { error: explain(e) };
  }
  process.stdout.write(JSON.stringify(out) + '\\n');
}
")

  (define lock (make-mutex))
  ;; #(root to-port from-port log-file) or #f
  (define state #f)
  ;; framework, file, mtime, props -> html, for this renderer's life
  (define cache (make-hashtable string-hash string=?))

  (define (shell-quote s) (string-append "'" (string-replace-all s "'" "'\\''") "'"))
  (define (node-command) (let ([n (getenv "CHEZSTRO_NODE")]) (if (and n (not (string=? n ""))) n "node")))

  (define (fail fmt . args)
    (raise (condition (make-error) (make-who-condition 'island) (make-message-condition (apply format fmt args)))))

  (define (stop!)
    (when state
      ;; closing its stdin ends the renderer
      (guard (c [#t (void)]) (close-port (vector-ref state 1)))
      (guard (c [#t (void)]) (close-port (vector-ref state 2)))
      (set! state #f)))

  ;; a new build: a new renderer, so changed islands and packages count
  (define (reset-island-ssr!)
    (with-mutex lock (stop!) (hashtable-clear! cache)))

  ;; the renderer runs in the project directory: paths must not be relative
  (define (absolute p) (if (and (> (string-length p) 0) (char=? (string-ref p 0) #\/)) p (path-join (current-directory) p)))

  (define (start! root)
    (let* ([root (absolute root)]
           [dir (path-join root ".chezstro-cache" "ssr")]
           [script (path-join dir "render.mjs")]
           [log (path-join dir "node.log")])
      (mkdir-p dir)
      (unless (and (file-exists? script) (string=? (read-file-string script) island-ssr-script))
        (write-file-string script island-ssr-script))
      (write-file-string log "")
      (let-values ([(to from err pid)
                    (open-process-ports
                      ;; production in builds, development in `chezstro dev`
                      (format "cd ~a && NODE_ENV=~a exec ~a --no-warnings ~a 2>>~a"
                              (shell-quote root) (if (current-dev?) "development" "production")
                              (shell-quote (let ([n (node-command)]) (if (string-contains n "/") (absolute n) n)))
                              (shell-quote script) (shell-quote log))
                      (buffer-mode block) (make-transcoder (utf-8-codec)))])
        (close-port err)
        (set! state (vector root to from log)))))

  (define (log-tail log)
    (let ([s (let ([s (guard (c [#t ""]) (read-file-string log))]) (if (string? s) s ""))])
      (string-trim (if (> (string-length s) 2000) (substring s (- (string-length s) 2000) (string-length s)) s))))

  (define (node-died log)
    (let ([tail (log-tail log)])
      (stop!)
      (fail "framework islands render on the server with Node.js, as in Astro, and it didn't answer~a\n  Install Node (or set CHEZSTRO_NODE to it), or give the island (client \"only\") to render it in the browser only."
            (if (string=? tail "") "." (string-append ":\n  " (string-replace-all tail "\n" "\n  "))))))

  ;; -> HTML string
  (define (render-framework-island name framework file props-json)
    (unless (member framework ssr-frameworks)
      (fail "island ~a: ~a components can't render on the server yet; give it (client \"only\")" name framework))
    (unless (file-exists? file)
      (fail "island ~a: no ~a" name file))
    (set! file (absolute file))
    (let ([key (string-append framework "\x0;" file "\x0;" (format "~a" (file-mtime file)) "\x0;" props-json)])
      (with-mutex lock
        (or (hashtable-ref cache key #f)
            (let ([root (current-root)])
              (unless (and state (equal? (vector-ref state 0) (absolute root))) (stop!) (start! root))
              (let* ([to (vector-ref state 1)] [from (vector-ref state 2)] [log (vector-ref state 3)]
                     [line (guard (c [(i/o-error? c) (eof-object)])
                             (put-string to (string-append "{\"file\":" (json->string file) ",\"framework\":" (json->string framework)
                                                           ",\"props\":" props-json "}\n"))
                             (flush-output-port to)
                             (get-line from))])
                (when (eof-object? line) (node-died log))
                (let* ([r (guard (c [#t #f]) (string->json line))]
                       [html (and (list? r) (assq 'html r))]
                       [err (and (list? r) (assq 'error r))])
                  (cond
                    [(and html (string? (cdr html)))
                     (hashtable-set! cache key (cdr html))
                     (cdr html)]
                    [err (fail "island ~a (~a) failed to render on the server:\n  ~a" name framework
                               (string-replace-all (format "~a" (cdr err)) "\n" "\n  "))]
                    [else (fail "island ~a: the renderer answered ~s" name line)])))))))))

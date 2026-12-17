#!chezscheme
;; chezstro-2tg.1
;; Framework islands rendered on the server, as Astro does: a Node process
;; (one per build, started on first use) imports src/islands/<Name>.js and
;; renders it with the framework's own server renderer. The answer goes
;; into the page, and the browser hydrates it.
(library (chezstro island-ssr)
  (export render-framework-island reset-island-ssr! ssr-frameworks island-ssr-script
          node-call)   ; chezstro-ui2.1
  (import (chezscheme) (chezstro util) (chezstro json) (chezstro context)
          (only (chezstro request) current-request)
          (only (chezstro env) current-env env-client-js))   ; chezstro-qww

  (define ssr-frameworks '("react" "preact" "vue" "svelte" "solid"))   ; chezstro-ui2.5

  (define island-ssr-script
    "// chezstro framework-island renderer: one JSON request per line on stdin,
// one JSON answer per line on stdout. Started by chezstro; exits on EOF.
import { pathToFileURL, fileURLToPath } from 'node:url';
import { createInterface } from 'node:readline';
import { statSync, readFileSync, existsSync } from 'node:fs';
import { join, relative } from 'node:path';

// stdout is the protocol: anything else written there (console.log, dir,
// table, process.stdout.write from a component or a library) goes to stderr
const answer = process.stdout.write.bind(process.stdout);
process.stdout.write = (...a) => process.stderr.write(...a);

const load = async (name) => {
  try { return await import(name); }
  catch (e) {
    if (e && e.code === 'ERR_MODULE_NOT_FOUND') {
      // chezstro-ui2.1: a scoped package is two segments
      const pkg = name.split('/').slice(0, name.startsWith('@') ? 2 : 1).join('/');
      const err = new Error(`can't find the package ${pkg}: install it in the project (npm install ${pkg})`);
      err.missing = true;
      throw err;
    }
    throw e;
  }
};

// chezstro-qww
// Islands may import chezstro's browser modules (/_chezstro/env.js and the
// like, base included). While rendering on the server those resolve to the
// project's .chezstro-cache/ssr/_chezstro/, which chezstro writes first.
// A module is there only when the site serves it; .base holds the site's
// base, which the import must start with.
// chezstro-2yc: the project is the one rendering: this process runs in its
// folder (one per project), so a helper outside it (a monorepo's shared
// code) finds this project's modules, never another's above it
function chezstroResolve(spec, ctx, next) {
  const m = /^(\\/(?:[^?#]*\\/)?)_chezstro\\/([\\w.-]+\\.js)(?:[?#].*)?$/.exec(spec);
  if (!m || !ctx.parentURL || !ctx.parentURL.startsWith('file:')) return next(spec, ctx);
  {
    const stubs = new URL('.chezstro-cache/ssr/_chezstro/', pathToFileURL(process.cwd() + '/'));
    const base = fileURLToPath(new URL('.base', stubs));
    if (existsSync(base)) {
      const b = readFileSync(base, 'utf8');
      if (m[1] !== b) throw new Error(spec + \" isn't on this site: with its base, import \" + b + '_chezstro/' + m[2]);
      const url = new URL(m[2], stubs);
      if (existsSync(fileURLToPath(url))) return { url: url.href, shortCircuit: true };
      const why = { 'env.js': 'it has no client variables (mark one client in (env ...))',
                    'actions.js': 'it has no src/actions.ss',
                    'prefetch.js': 'prefetch is off in its config' }[m[2]];
      throw new Error(spec + (why ? \" isn't on this site: \" + why
        : \" is one of chezstro's browser modules, with no server version: import it from a script, or give the island (client \\\"only\\\")\"));
    }
  }
  return next(spec, ctx);
}
// in this thread when Node can (a hook on another thread slows every import)
try {
  const mod = await import('node:module');
  if (mod.registerHooks) mod.registerHooks({ resolve: chezstroResolve });
  else if (mod.register) mod.register('data:text/javascript,' + encodeURIComponent(
    \"import { existsSync, readFileSync } from 'node:fs'; import { fileURLToPath, pathToFileURL } from 'node:url';\\n\" +
    'export ' + chezstroResolve.toString().replace('function chezstroResolve', 'function resolve')));
} catch {}

const servers = {
  async react(C, props, prefix) {
    const { createElement } = await load('react');
    const { renderToString } = await load('react-dom/server');
    // chezstro-ui2.14: useId ids unique on the page
    return renderToString(createElement(C, props), prefix ? { identifierPrefix: prefix } : undefined);
  },
  // chezstro-ui2.5: from the server builds of .svelte and Solid islands
  async svelte(C, props, prefix) {
    const { render } = await load('svelte/server');
    // its ids add their own -
    return render(C, { props, ...(prefix ? { idPrefix: prefix.replace(/-$/, '') } : {}) }).body;
  },
  async solid(C, props, prefix) {
    const { renderToStringAsync, generateHydrationScript, createComponent } = await load('solid-js/web');
    // resources resolve before it's sent; Solid's hydration script first,
    // which the data its resources serialize needs (it does nothing twice)
    const html = await renderToStringAsync(() => createComponent(C, props), prefix ? { renderId: prefix } : undefined);
    return generateHydrationScript() + html;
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

// chezstro-ui2.1
// Stylesheets: Sass for .scss/.sass, then PostCSS with the project's
// postcss.config, or with Tailwind's plugin when the sheet imports
// tailwindcss and there's no config (as Astro sets it up).
const configNames = ['postcss.config.mjs', 'postcss.config.js', 'postcss.config.cjs'];
async function postcssPlugins(root, code) {
  const name = configNames.find((n) => existsSync(join(root, n)));
  if (name) {
    const f = join(root, name);
    let cfg = await import(pathToFileURL(f).href + '?v=' + statSync(f).mtimeMs);
    cfg = cfg.default ?? cfg;
    if (typeof cfg === 'function') cfg = await cfg({ env: process.env.NODE_ENV });
    const ps = cfg.plugins || [];
    if (Array.isArray(ps)) return ps.filter(Boolean);
    const out = [];
    for (const [pkg, opts] of Object.entries(ps)) {
      if (opts === false) continue;
      // a relative plugin is the project's own file
      const m = await load(pkg.startsWith('.') ? pathToFileURL(join(root, pkg)).href : pkg);
      const plugin = m.default ?? m;
      out.push(opts === true || opts == null ? plugin() : plugin(opts));
    }
    return out;
  }
  // as chezstro's own check: any spacing, url(), a subpath
  if (/@import\\s*[\"']tailwindcss[\"'/]|@tailwind\\s/.test(code)) {
    const m = await load('@tailwindcss/postcss');
    return [(m.default ?? m)({ base: root })];
  }
  return null;
}
async function css({ file, root }) {
  let code;
  if (/\\.s[ac]ss$/i.test(file)) {
    const sass = await load('sass');
    code = sass.compile(file, { loadPaths: [join(root, 'node_modules')] }).css;
  } else code = readFileSync(file, 'utf8');
  const plugins = await postcssPlugins(root, code);
  if (plugins) {
    const m = await load('postcss');
    const postcss = m.default ?? m;
    code = (await postcss(plugins).process(code, { from: file, map: false })).css;
  }
  return { css: code };
}
async function island(req) {
  const { file, framework, props, prefix } = req;
  const render = servers[framework];
  if (!render) throw new Error(`no server renderer for ${framework}`);
  // a changed file is imported afresh
  const mod = await import(pathToFileURL(file).href + '?v=' + statSync(file).mtimeMs);
  if (typeof mod.default === 'undefined') throw new Error('the module has no default export');
  return { html: await render(mod.default, props || {}, prefix) };
}
// chezstro-ui2.2
// Scripts and islands in TypeScript or JSX, compiled (and their own
// imports bundled) with esbuild. Islands keep npm packages as imports, for
// the import map; scripts bundle them, as Astro does. JSX is React's
// automatic runtime unless a tsconfig.json or jsconfig.json sets its own.
// which JSX options a tsconfig.json or jsconfig.json sets: esbuild reads
// those itself, and gets the others from chezstro
function ownJsx(root) {
  const own = { jsx: false, jsxImportSource: false };
  for (const n of ['tsconfig.json', 'jsconfig.json']) {
    const f = join(root, n);
    if (!existsSync(f)) continue;
    const text = readFileSync(f, 'utf8');
    if (/\"jsx\"\\s*:/.test(text)) own.jsx = true;
    if (/\"jsxImportSource\"\\s*:/.test(text)) own.jsxImportSource = true;
  }
  return own;
}
// chezstro-ui2.5: .svelte files and Solid JSX need their own compilers,
// once for the browser (hydratable) and once for the server
// (the Scheme side asks the same: a quoted 'solid-js or \"solid-js)
const solidSource = (src) => /['\"]solid-js(\\/[^'\"]*)?['\"]/.test(src);
// a Svelte error with its place
const svelteError = (e, path, src) => ({ errors: [{ text: e.message.split('\\n')[0],
  location: e.start ? { file: path, line: e.start.line, column: e.start.column, lineText: src.split('\\n')[e.start.line - 1] || '' } : { file: path } }] });
function frameworkPlugin(esbuild, ssr, css, solidAll) {
  return { name: 'chezstro-frameworks', setup(b) {
    b.onLoad({ filter: /\\.svelte$/ }, async (a) => {
      const { compile } = await load('svelte/compiler');
      const src = readFileSync(a.path, 'utf8');
      let out;
      let id = null;   // chezstro-l56: the class hash, which the browser looks for as an id
      try {
        out = compile(src, {
          generate: ssr ? 'server' : 'client', filename: a.path,
          // the server's CSS goes in the page's <head>; a browser-only island injects its own
          css: ssr ? 'external' : 'injected',
          // classes from the CSS itself, so an edited style is new to the page,
          // and the file (chezstro-l56: two components' same <style> differ)
          cssHash: ({ hash, css: text }) =>
            (id = 'svelte-' + hash(relative(b.initialOptions.absWorkingDir || '', a.path) + '\\n' + text)),
        });
      } catch (e) { return svelteError(e, a.path, src); }
      if (ssr && out.css && out.css.code) css.push({ id, code: out.css.code });   // chezstro-l56
      return { contents: out.js.code, loader: 'js' };
    });
    // runes in .svelte.js / .svelte.ts modules
    b.onLoad({ filter: /\\.svelte\\.[jt]s$/ }, async (a) => {
      const { compileModule } = await load('svelte/compiler');
      let src = readFileSync(a.path, 'utf8');
      if (a.path.endsWith('.ts')) src = (await esbuild.transform(src, { loader: 'ts', sourcefile: a.path })).code;
      try {
        return { contents: compileModule(src, { generate: ssr ? 'server' : 'client', filename: a.path }).js.code, loader: 'js' };
      } catch (e) { return svelteError(e, a.path, src); }
    });
    b.onLoad({ filter: /\\.[jt]sx$/ }, async (a) => {
      const src = readFileSync(a.path, 'utf8');
      // a Solid island's JSX is all Solid's, its children's without imports too
      if (!solidAll && !solidSource(src)) return undefined;
      const babel = await load('@babel/core');
      const preset = await load('babel-preset-solid');
      // types out first, JSX kept for Solid's compiler
      const plain = (await esbuild.transform(src, { loader: a.path.endsWith('.tsx') ? 'tsx' : 'jsx', jsx: 'preserve', sourcefile: a.path })).code;
      const out = await (babel.transformAsync ?? babel.default.transformAsync)(plain, {
        filename: a.path, babelrc: false, configFile: false, sourceType: 'module',
        presets: [[preset.default ?? preset, { generate: ssr ? 'ssr' : 'dom', hydratable: true }]],
      });
      return { contents: out.code, loader: 'js' };
    });
  } };
}
async function js({ file, root, bundlePackages, jsxImportSource, minify, frameworks, ssr }) {
  const m = await load('esbuild');
  const esbuild = m.default ?? m;
  const css = [];
  const opts = {
    entryPoints: [file], bundle: true, write: false, format: 'esm', platform: ssr ? 'node' : 'browser',
    // server builds unminified, so their errors point somewhere; the metafile
    // lists the packages it imports
    absWorkingDir: root, logLevel: 'silent', minify: !!minify && !ssr, charset: 'utf8', metafile: true,
    define: { 'process.env.NODE_ENV': JSON.stringify(process.env.NODE_ENV || 'production') },
  };
  if (!bundlePackages) opts.packages = 'external';
  // chezstro-qww: chezstro's own modules (/_chezstro/actions.js) are URLs on the site
  const runtime = { name: 'chezstro-runtime', setup(b) {
    b.onResolve({ filter: /^\\/(?:[^?#]*\\/)?_chezstro\\/[\\w.-]+\\.js(?:[?#].*)?$/ },
      (a) => a.kind === 'entry-point' ? undefined : { path: a.path, external: true });
  } };
  if (frameworks) opts.plugins = [frameworkPlugin(esbuild, ssr, css,
    /\\.[jt]sx$/.test(file) && solidSource(readFileSync(file, 'utf8')))];   // chezstro-ui2.5
  opts.plugins = [runtime, ...(opts.plugins || [])];   // chezstro-qww
  const own = ownJsx(root);
  if (!own.jsx) opts.jsx = 'automatic';
  if (!own.jsxImportSource) opts.jsxImportSource = jsxImportSource || 'react';
  try {
    const r = await esbuild.build(opts);
    const imports = [...new Set(Object.values(r.metafile.outputs).flatMap((o) => o.imports.filter((i) => i.external).map((i) => i.path)))];
    // chezstro-l56: each component's CSS with its id (Svelte's hash)
    return { js: r.outputFiles[0].text, css: css.map((c) => c.code).join('\\n'), styles: css, imports };
  } catch (e) {
    if (e && Array.isArray(e.errors) && e.errors.length) {
      throw { message: e.errors.slice(0, 5).map((x) => (x.location
        ? `${relative(root, x.location.file)}:${x.location.line}:${x.location.column + 1}: ` : '') + x.text).join('\\n') };
    }
    throw e;
  }
}
// chezstro-ui2.3: plain JavaScript minified as it is, imports and all
async function minifyJs({ code, file }) {
  const m = await load('esbuild');
  const esbuild = m.default ?? m;
  try {
    return { js: (await esbuild.transform(code, { minify: true, loader: 'js', charset: 'utf8', sourcefile: file })).code };
  } catch (e) {
    // file:line:col: message, as for a build
    if (e && Array.isArray(e.errors) && e.errors.length) {
      throw { message: e.errors.slice(0, 5).map((x) => (x.location
        ? `${x.location.file}:${x.location.line}:${x.location.column + 1}: ` : '') + x.text).join('\\n') };
    }
    throw e;
  }
}
// a missing package by name; otherwise the message and the top of the stack
function explain(e) {
  if (e && e.missing) return e.message;
  const msg = String((e && e.message) || e);
  const pkg = e && e.code === 'ERR_MODULE_NOT_FOUND' && /Cannot find package '([^']+)'/.exec(msg);
  if (pkg) {
    const name = pkg[1].startsWith('@') ? pkg[1].split('/').slice(0, 2).join('/') : pkg[1].split('/')[0];
    return `can't find the package ${name}: install it in the project (npm install ${name})`;
  }
  // chezstro-qww: from the resolve hook, whose stack is its own source
  if (/is one of chezstro's browser modules|_chezstro\\/[\\w.-]+\\.js isn't on this site/.test(msg)) return msg.split('\\n')[0];
  const stack = String((e && e.stack) || msg).split('\\n');
  return stack.slice(0, 6).join('\\n') + (stack.length > 6 ? '\\n    ...' : '');
}

const rl = createInterface({ input: process.stdin, crlfDelay: Infinity });
for await (const line of rl) {
  let out;
  let id = null;
  try {
    const req = JSON.parse(line);
    id = req.id;
    // chezstro-ui2.1
    if (req.op === 'css') out = await css(req);
    else if (req.op === 'js') out = await js(req);   // chezstro-ui2.2
    else if (req.op === 'minify-js') out = await minifyJs(req);   // chezstro-ui2.3
    else out = await island(req);
  } catch (e) {
    out = { error: explain(e) };
  }
  // tagged with the request's id: chezstro skips anything else
  // on a line of its own, even after a stray write with no newline
  answer('\\n\\u0001chz ' + JSON.stringify({ id, ...out }) + '\\n');
}
// stdin closed: chezstro is done, even if a component left a timer running
process.exit(0);
")

  (define lock (make-mutex))
  ;; #(root to-port from-port log-file) or #f
  (define state #f)
  ;; framework, file, mtime, props -> html, for this renderer's life (a
  ;; build); pages rendered per request aren't cached
  (define cache (make-hashtable string-hash string=?))
  (define next-id 0)
  (define tag (string #\x1 #\c #\h #\z #\space))

  ;; the answer to request id: lines that aren't one (a stray write) or
  ;; answer an earlier request are skipped. -> alist, #f, or eof
  (define (read-answer from id)
    (let loop ()
      (let ([line (get-line from)])
        (cond
          [(eof-object? line) line]
          ;; the tag can follow stray output that wrote no newline
          [(not (string-contains line tag)) (loop)]
          [else
           (let* ([at (+ (string-contains line tag) (string-length tag))]
                  [r (guard (c [#t #f]) (string->json (substring line at (string-length line))))]
                  [rid (and (list? r) (assq 'id r))])
             (cond [(not rid) #f]
                   [(eqv? (cdr rid) id) r]
                   [(and (number? (cdr rid)) (< (cdr rid) id)) (loop)]
                   [else #f]))]))))

  (define (shell-quote s) (string-append "'" (string-replace-all s "'" "'\\''") "'"))
  (define (node-command) (let ([n (getenv "CHEZSTRO_NODE")]) (if (and n (not (string=? n ""))) n "node")))

  (define (fail fmt . args) (apply fail-as 'island fmt args))
  ;; chezstro-ui2.1: errors name what asked for Node
  (define (fail-as who fmt . args)
    (raise (condition (make-error) (make-who-condition who) (make-message-condition (apply format fmt args)))))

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
        ;; chezstro-ui2.7: pid, the request's deadline, whether it ran out
        (set! state (vector root to from log pid (box #f) (box #f)))
        (watch! state))))

  ;; chezstro-ui2.7
  ;; (node-timeout . 60): seconds one request may take; #f for no limit.
  (define (node-timeout)
    (let ([t (config-ref 'node-timeout 60)])
      (cond [(not t) #f]
            [(and (real? t) (finite? t) (> t 0)) t]
            [else (fail-as 'config "node-timeout must be a positive number of seconds, or #f (no limit), not ~s" t)])))
  (define (seconds n) (format "~a second~a" n (if (eqv? n 1) "" "s")))
  ;; the deadline and the ran-out flag change together, under this lock
  (define watch-lock (make-mutex))
  (define (now-ms) (let ([t (current-time 'time-monotonic)]) (+ (* (time-second t) 1000) (quotient (time-nanosecond t) 1000000))))
  ;; A thread per Node process: past a request's deadline it kills Node,
  ;; which ends the wait for its answer. It stops with its process.
  (define (watch! st)
    (fork-thread
      (lambda ()
        (let loop ()
          (sleep (make-time 'time-duration 100000000 0))
          (when (eq? state st)
            (if (with-mutex watch-lock
                  (let ([d (unbox (vector-ref st 5))])
                    (and d (> (now-ms) d) (not (unbox (vector-ref st 6)))
                         (begin (set-box! (vector-ref st 6) #t) #t))))
                ;; Node and everything under it, listed before any is killed:
                ;; one left over would hold the pipe open
                (system (format "t() { for c in $(pgrep -P $1 2>/dev/null); do echo $c; t $c; done; }; kill -9 ~a $(t ~a) 2>/dev/null"
                                (vector-ref st 4) (vector-ref st 4)))
                (loop)))))))

  (define (log-tail log)
    (let ([s (let ([s (guard (c [#t ""]) (read-file-string log))]) (if (string? s) s ""))])
      (string-trim (if (> (string-length s) 2000) (substring s (- (string-length s) 2000) (string-length s)) s))))

  (define (node-died log why)
    (let ([tail (log-tail log)])
      (stop!)
      (fail-as (car why) "~a, and it didn't answer~a\n  Install Node (or set CHEZSTRO_NODE to it)~a"
            (cadr why)
            (if (string=? tail "") "." (string-append ":\n  " (string-replace-all tail "\n" "\n  ")))
            (cddr why))))

  ;; chezstro-ui2.1
  ;; One request to the Node process, which is started on first use. fields
  ;; is the request's JSON members ("\"op\":\"css\",..."); who names the
  ;; thing asked for in errors, and why is (who what-needs-node . remedy).
  ;; -> the answer's alist, without a garbled or missing one
  (define (node-call who why fields)
    (with-mutex lock
      (let ([root (current-root)])
        (unless (and state (equal? (vector-ref state 0) (absolute root))) (stop!) (start! root))
        (set! next-id (+ next-id 1))
        (let* ([id next-id]
               [st state]
               [to (vector-ref st 1)] [from (vector-ref st 2)] [log (vector-ref st 3)]
               [limit (node-timeout)]
               [r (dynamic-wind
                    (lambda () (with-mutex watch-lock (set-box! (vector-ref st 5) (and limit (+ (now-ms) (exact (round (* limit 1000))))))))
                    (lambda ()
                      (guard (c [(i/o-error? c) (eof-object)])
                        (put-string to (string-append "{\"id\":" (number->string id) "," fields "}\n"))
                        (flush-output-port to)
                        (read-answer from id)))
                    (lambda () (with-mutex watch-lock (set-box! (vector-ref st 5) #f))))])
          ;; chezstro-ui2.7: ran out, even if an answer got through as Node died
          (when (with-mutex watch-lock (unbox (vector-ref st 6)))
            (stop!)
            (fail-as (car why) "~a took longer than ~a in Node, so it was stopped. If it needs longer, raise (node-timeout . ~a) in the config"
                     who (seconds limit) (* 2 limit)))
          (when (eof-object? r) (node-died log why))
          ;; an answer that makes no sense: this process can't be trusted
          (unless r (stop!) (fail-as (car why) "~a: Node's answer was garbled; it's restarted for the next request" who))
          r))))

  (define island-why
    '(island "framework islands render on the server with Node.js, as in Astro" .
      ", or give the island (client \"only\") to render it in the browser only."))

;; chezstro-qww
  ;; What an island's import of /_chezstro/<name>.js finds while Node renders
  ;; it: the client variables, and stand-ins for modules that only make
  ;; sense in a browser, only those the site serves, and .base, the base
  ;; an import must use. Written before a render, when they changed.
  (define server-actions-js
    "// chezstro: actions are called in the browser; these stand-ins only fail
const reserved = new Set(['then', 'toJSON', 'constructor', 'toString', 'valueOf', 'inspect']);
// the names the browser's actions have, as there
export const actions = new Proxy({}, {
  get: (target, name) =>
    typeof name === 'string' && /^[A-Za-z0-9_-]+$/.test(name) && !reserved.has(name)
      ? () => {
          throw new Error('actions.' + name + ' was called while rendering on the server: call actions from event handlers or effects');
        }
      : target[name],
});
")
  (define stubs-written (make-hashtable string-hash string=?))
  (define (write-runtime-stubs!)
    (let ([dir (path-join (absolute (current-root)) ".chezstro-cache" "ssr" "_chezstro")]
          [base (let ([b (config-ref 'base "/")]) (if (string-suffix? "/" b) b (string-append b "/")))]
          [env-js (env-client-js (current-env))])
      (for-each (lambda (f)
                  (let ([file (path-join dir (car f))])
                    (if (cdr f)
                        (unless (and (equal? (hashtable-ref stubs-written file #f) (cdr f)) (file-exists? file))
                          (write-file-string file (cdr f))
                          (hashtable-set! stubs-written file (cdr f)))
                        (begin
                          (hashtable-delete! stubs-written file)
                          (when (file-exists? file) (delete-file file))))))
                `((".base" . ,base)
                  ("env.js" . ,env-js)
                  ("actions.js" . ,(and (file-exists? (src-path "actions.ss")) server-actions-js))
                  ("prefetch.js" . ,(and (config-ref 'prefetch #f) "export function prefetch() {}\n"))))))

  ;; -> HTML string
  (define render-framework-island
    (case-lambda
      [(name framework file props-json) (render-framework-island* name framework file props-json #f)]
      [(name framework file props-json prefix) (render-framework-island* name framework file props-json prefix)]))   ; chezstro-ui2.14
  (define (render-framework-island* name framework file props-json prefix)
    (unless (member framework ssr-frameworks)
      (fail "island ~a: ~a components can't render on the server yet; give it (client \"only\")" name framework))
    (unless (file-exists? file)
      (fail "island ~a: no ~a" name file))
    (set! file (absolute file))
    (let ([key (string-append framework "\x0;" file "\x0;" (format "~a" (file-mtime file)) "\x0;" props-json "\x0;" (or prefix ""))])
      (with-mutex lock
        (or (hashtable-ref cache key #f)
            (let ([r (begin
                       (write-runtime-stubs!)   ; chezstro-qww
                       (node-call (string-append "island " name) island-why
                                (string-append "\"file\":" (json->string file) ",\"framework\":" (json->string framework)
                                               (if prefix (string-append ",\"prefix\":" (json->string prefix)) "")
                                               ",\"props\":" props-json)))])
                (let* ([html (assq 'html r)]
                       [err (assq 'error r)])
                  (cond
                    [(and html (string? (cdr html)))
                     (unless (current-request) (hashtable-set! cache key (cdr html)))
                     (cdr html)]
                    [err (fail "island ~a (~a) failed to render on the server:\n  ~a" name framework
                               (string-replace-all (format "~a" (cdr err)) "\n" "\n  "))]
                    [else (stop!) (fail "island ~a: the renderer's answer had no HTML; it's restarted for the next render" name)]))))))))

#!chezscheme
;; chezstro-pfu.4
;; Server islands, like Astro's server:defer. In a page:
;;
;;   `(server-island (@ (component "Avatar") (props ((user . ,id))))
;;      (p "Loading…"))                            ; fallback, shown until it loads
;;
;; The page gets a placeholder holding the fallback; a script fetches
;; <base>_server-islands/Avatar?p=<token> and puts the component's HTML in
;; its place. The token is the props, encrypted with XChaCha20-Poly1305 and
;; bound to the component's name, so visitors can neither read nor change
;; them. The key is CHEZSTRO_ISLANDS_KEY (32 bytes, base64) when it is set,
;; or one generated into .chezstro-cache/islands.key.
(library (chezstro server-islands)
  (export server-island-token server-island-props islands-key-file
          server-island-placeholder valid-island-name? islands-env-key
          server-islands-used reset-server-islands-used! write-private-file
          islands-key-id-file write-islands-key-id! islands-key-mismatch)   ; chezstro-2tg.9
  (import (chezscheme) (chezstro util) (chezstro context) (chezstro sodium)
          (only (chezstro env) parse-dotenv))

  ;; set when a page renders a server island, so the build writes the
  ;; client islands runtime that islands inside it may need
  ;; chezstro-2tg.9: per thread, so builds in other threads don't reset it
  (define used (make-thread-parameter #f))
  (define (server-islands-used) (used))
  (define (reset-server-islands-used!) (used #f))

  ;; CHEZSTRO_ISLANDS_KEY from the process environment, else from .env
  (define (islands-env-key root)
    (let ([e (getenv "CHEZSTRO_ISLANDS_KEY")])
      (if (and e (> (string-length e) 0))
          e
          (let ([f (path-join root ".env")])
            (and (file-exists? f)
                 ;; chezstro-2tg.9: parsed again only when the file changes
                 (let* ([stamp (let ([t (file-modification-time f)]) (list f (time-second t) (time-nanosecond t) (bytevector-length (read-file-bytes f))))]
                        [hit (with-mutex key-lock (and dotenv-cache (equal? (car dotenv-cache) stamp) dotenv-cache))]
                        [v (if hit
                               (cdr hit)
                               (let ([v (assoc "CHEZSTRO_ISLANDS_KEY" (parse-dotenv (let ([t (read-file-string f)]) (if (string? t) t ""))))])
                                 (let ([v (and v (> (string-length (cdr v)) 0) (cdr v))])
                                   (with-mutex key-lock (set! dotenv-cache (cons stamp v)))
                                   v)))])
                   v))))))
  (define dotenv-cache #f)   ; ((file . mtime) . value)

  ;; written aside with no access for others before any byte goes in, then
  ;; renamed into place
  (define (write-private-file f text)
    (let ([tmp (string-append f "." (unique-suffix) ".tmp")])
      (mkdir-p (path-parent f))
      (write-file-string tmp "")
      (chmod tmp #o600)
      (write-file-string tmp text)
      (rename-file tmp f)))

  (define (islands-key-file root) (path-join root ".chezstro-cache" "islands.key"))

  (define keys (make-hashtable string-hash string=?))   ; root -> key
  (define key-lock (make-mutex))

  (define (islands-key)
    (unless (sodium-available?) (error 'server-island sodium-missing-message))
    (let ([env (islands-env-key (current-root))])
      (if env
          (let ([k (base64url-decode (string-trim env))])
            (unless (and k (= (bytevector-length k) aead-key-bytes))
              (error 'server-island "CHEZSTRO_ISLANDS_KEY must be 32 bytes in base64 (make one with: openssl rand -base64 32)"))
            k)
          (let ([root (current-root)])
            (with-mutex key-lock
              (or (hashtable-ref keys root #f)
                  (let* ([f (islands-key-file root)]
                         [k (or (and (not (file-exists? f)) (create-key-file f))
                                (read-key-file f))])
                    (hashtable-set! keys root k)
                    k)))))))

  ;; chezstro-2tg.9: one process makes the key. A lock directory decides
  ;; which (mkdir is atomic and fails when it exists); the key is written
  ;; inside it, mode 0700, so no other user can open the file at any point,
  ;; then renamed into place whole.
  ;; -> the new key, or #f when another process is making it or made it
  (define (create-key-file f)
    (mkdir-p (path-parent f))
    (let ([lock (string-append f ".lock")])
      (and (guard (c [#t (if (or (file-directory? lock) (file-exists? f)) #f (raise c))])   ; lost the race, or a real error
             (mkdir lock #o700)
             #t)
           (let ([tmp (path-join lock "key")])
             (dynamic-wind
               void
               (lambda ()
                 (and (not (file-exists? f))
                      (let ([k (random-bytes aead-key-bytes)])
                        (write-file-string tmp (string-append (base64url-encode k) "\n"))
                        (chmod tmp #o600)
                        (rename-file tmp f)
                        k)))
               (lambda ()
                 (when (file-exists? tmp) (delete-file tmp))
                 (delete-directory lock)))))))

  ;; The file appears whole (a rename), so one that exists but doesn't hold
  ;; a key is damaged. Wait only while another process is making it.
  (define (read-key-file f)
    (let ([lock (string-append f ".lock")])
      (let loop ([tries 0])
        (cond
          [(file-exists? f)
           (or (decode-key (read-file-string f))
               (error 'server-island (format "~a is damaged: delete it to make a new key (pages built with the old one must be rebuilt)" f)))]
          [(and (file-directory? lock) (< tries 40))
           (sleep (make-time 'time-duration 50000000 0))
           (loop (+ tries 1))]
          [(file-directory? lock)
           (error 'server-island (format "~a is being made by another process, or one that stopped: remove ~a (rm -r) if none is running" f lock))]
          [else (or (create-key-file f) (loop tries))]))))

  ;; text -> 32-byte key, or #f
  (define (decode-key t)
    (let ([k (and (string? t) (base64url-decode (string-trim t)))])
      (and k (= (bytevector-length k) aead-key-bytes) k)))

  ;; chezstro-2tg.9: a non-secret fingerprint of the key the pages were built
  ;; with, so a server started with another key can say so
  (define (islands-key-id-file root) (path-join root ".chezstro-cache" "islands.key-id"))
  (define (key-id k) (base64url-encode (generichash 16 (string->utf8 "chezstro key id v1") k)))
  (define (write-islands-key-id! root)
    (write-file-string (islands-key-id-file root) (string-append (key-id (islands-key)) "\n")))
  ;; -> #f when fine, else why this server can't open the pages' islands.
  ;; Makes no key.
  (define (islands-key-mismatch root)
    (let ([f (islands-key-id-file root)])
      (and (file-exists? f) (sodium-available?)
           (let* ([want (string-trim (read-file-string f))]
                  [env (islands-env-key root)]
                  [file? (file-exists? (islands-key-file root))]
                  [k (cond [env (decode-key env)]
                           [file? (decode-key (read-file-string (islands-key-file root)))]
                           [else #f])])
             (cond
               [(and env (not k)) "CHEZSTRO_ISLANDS_KEY isn't a 32-byte key in base64, so server islands won't load"]
               [(and file? (not k)) (format "~a is damaged, so server islands won't load: delete it and rebuild" (islands-key-file root))]
               [(not k) "the pages were built with a server islands key, but this server has none: set CHEZSTRO_ISLANDS_KEY to the build's key"]
               [(not (string=? (key-id k) want))
                "this server's islands key isn't the one the pages were built with, so their server islands will show only their fallbacks: set CHEZSTRO_ISLANDS_KEY to the build's key, or rebuild"]
               [else #f])))))

  (define (valid-island-name? s)
    (and (string? s) (> (string-length s) 0)
         (for-all (lambda (c) (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\- #\_)))) (string->list s))))

  ;; props: an alist of plain data (what `write` and `read` give back as it was)
  (define (server-island-token name props)
    (let ([text (with-output-to-string (lambda () (write props)))])
      (unless (guard (c [#t #f]) (equal? (read (open-input-string text)) props))
        (error 'server-island (format "~a: props must be plain data (strings, numbers, booleans, symbols, lists), got ~s" name props)))
      (base64url-encode (aead-encrypt (islands-key) (string->utf8 text) (string->utf8 name)))))

  ;; -> the props, or #f when the token isn't one this server made for name
  (define (server-island-props name token)
    (let* ([bv (base64url-decode token)]
           [plain (and bv (aead-decrypt (islands-key) bv (string->utf8 name)))])
      (and plain
           (guard (c [#t #f])
             (let ([v (read (open-input-string (utf8->string plain)))])
               (and (list? v) v))))))

  ;; Fetches the island and swaps it in; on an error the fallback stays.
  ;; chezstro-l56: a <style id> (a Svelte island's CSS) goes in <head>, where
  ;; Svelte looks for it, once.
  ;; Classic (not module) script, so document.currentScript finds its
  ;; placeholder.
  (define loader-js
    "(function(s){var el=s.previousElementSibling;fetch(el.getAttribute('data-src'),{credentials:'same-origin'}).then(function(r){if(!r.ok)throw new Error(r.status);return r.text()}).then(function(h){var t=document.createElement('template');t.innerHTML=h;var f=t.content;f.querySelectorAll('script').forEach(function(o){var n=document.createElement('script');for(var i=0;i<o.attributes.length;i++)n.setAttribute(o.attributes[i].name,o.attributes[i].value);n.textContent=o.textContent;o.replaceWith(n)});f.querySelectorAll('style[id]').forEach(function(st){if(document.getElementById(st.id))st.remove();else document.head.appendChild(st)});el.replaceWith(f);s.remove()}).catch(function(e){console.warn('server island '+el.getAttribute('data-component')+' failed to load:',e)})})(document.currentScript)")

  ;; -> SXML nodes for the page: the placeholder and its script
  (define server-island-placeholder
    (case-lambda
      [(name props fallback) (server-island-placeholder* name props fallback #f)]
      ;; chezstro-ui2.14: id, its place on the page, for its React islands' useId
      [(name props fallback id) (server-island-placeholder* name props fallback id)]))
  (define (server-island-placeholder* name props fallback id)
    (let* ([base (let ([b (config-ref 'base "/")]) (if (string-suffix? "/" b) b (string-append b "/")))]
           [src (string-append base "_server-islands/" name "?p=" (server-island-token name props)
                               (if id (string-append "&i=" id) ""))])
      (used #t)
      (list `(chez-server-island (@ (data-component ,name) (data-src ,src)) ,@fallback)
            `(script (*raw* ,loader-js)))))
  )

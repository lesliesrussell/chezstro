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
          server-islands-used reset-server-islands-used! write-private-file)
  (import (chezscheme) (chezstro util) (chezstro context) (chezstro sodium)
          (only (chezstro env) parse-dotenv))

  ;; set when a page renders a server island, so the build writes the
  ;; client islands runtime that islands inside it may need
  (define used #f)
  (define (server-islands-used) used)
  (define (reset-server-islands-used!) (set! used #f))

  ;; CHEZSTRO_ISLANDS_KEY from the process environment, else from .env
  (define (islands-env-key root)
    (let ([e (getenv "CHEZSTRO_ISLANDS_KEY")])
      (if (and e (> (string-length e) 0))
          e
          (let ([f (path-join root ".env")])
            (and (file-exists? f)
                 (let ([v (assoc "CHEZSTRO_ISLANDS_KEY" (parse-dotenv (let ([t (read-file-string f)]) (if (string? t) t ""))))])
                   (and v (> (string-length (cdr v)) 0) (cdr v))))))))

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
                         [k (if (file-exists? f)
                                (let ([k (base64url-decode (string-trim (read-file-string f)))])
                                  (unless (and k (= (bytevector-length k) aead-key-bytes))
                                    (error 'server-island (format "~a is damaged: delete it to make a new key (pages built with the old one must be rebuilt)" f)))
                                  k)
                                (let ([k (random-bytes aead-key-bytes)])
                                  (write-private-file f (string-append (base64url-encode k) "\n"))
                                  k))])
                    (hashtable-set! keys root k)
                    k)))))))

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
  ;; Classic (not module) script, so document.currentScript finds its
  ;; placeholder.
  (define loader-js
    "(function(s){var el=s.previousElementSibling;fetch(el.getAttribute('data-src'),{credentials:'same-origin'}).then(function(r){if(!r.ok)throw new Error(r.status);return r.text()}).then(function(h){var t=document.createElement('template');t.innerHTML=h;var f=t.content;f.querySelectorAll('script').forEach(function(o){var n=document.createElement('script');for(var i=0;i<o.attributes.length;i++)n.setAttribute(o.attributes[i].name,o.attributes[i].value);n.textContent=o.textContent;o.replaceWith(n)});el.replaceWith(f);s.remove()}).catch(function(e){console.warn('server island '+el.getAttribute('data-component')+' failed to load:',e)})})(document.currentScript)")

  ;; -> SXML nodes for the page: the placeholder and its script
  (define (server-island-placeholder name props fallback)
    (let* ([base (let ([b (config-ref 'base "/")]) (if (string-suffix? "/" b) b (string-append b "/")))]
           [src (string-append base "_server-islands/" name "?p=" (server-island-token name props))])
      (set! used #t)
      (list `(chez-server-island (@ (data-component ,name) (data-src ,src)) ,@fallback)
            `(script (*raw* ,loader-js)))))
  )

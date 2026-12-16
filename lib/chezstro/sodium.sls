#!chezscheme
;; chezstro-pfu.4
;; Authenticated encryption through libsodium (XChaCha20-Poly1305), when it
;; is installed: `brew install libsodium`, `apt install libsodium23`.
;; CHEZSTRO_LIBSODIUM may name the library file. Nothing else in chezstro
;; needs it, so it is loaded on first use.
(library (chezstro sodium)
  (export sodium-available? sodium-missing-message random-bytes aead-random-nonce? generichash
          aead-key-bytes aead-encrypt aead-decrypt
          base64url-encode base64url-decode)
  (import (chezscheme))

  (define sodium-missing-message
    "server islands encrypt their props with libsodium, which isn't installed (brew install libsodium, or apt install libsodium23; CHEZSTRO_LIBSODIUM may name the library file)")

  (define loaded #f)   ; #f: not tried; 'yes or 'no
  (define load-lock (make-mutex))

  (define (sodium-available?)
    (with-mutex load-lock
      (unless loaded
        (set! loaded
          (if (and (let ([e (getenv "CHEZSTRO_LIBSODIUM")])
                     (if (and e (> (string-length e) 0))
                         ;; named: that file or nothing
                         (or (guard (c [#t #f]) (load-shared-object e) #t)
                             (error 'sodium (format "CHEZSTRO_LIBSODIUM names ~a, which can't be loaded" e)))
                         ;; full paths before bare names, which macOS also
                         ;; looks for in the current directory
                         (exists (lambda (name) (guard (c [#t #f]) (load-shared-object name) #t))
                                 '("/opt/homebrew/lib/libsodium.dylib" "/usr/local/lib/libsodium.dylib"
                                   "/usr/lib/x86_64-linux-gnu/libsodium.so.23" "/usr/lib/aarch64-linux-gnu/libsodium.so.23"
                                   "/usr/lib/libsodium.so.23" "/usr/lib/libsodium.so.26" "/usr/lib64/libsodium.so.23"
                                   "libsodium.so.26" "libsodium.so.23" "libsodium.so" "libsodium.dylib" "libsodium.dll"))))
                   ;; 0: initialised now, 1: already; -1: failed
                   (>= ((foreign-procedure "sodium_init" () int)) 0))
              'yes
              'no)))
      (eq? loaded 'yes)))

  (define (need)
    (unless (sodium-available?) (error 'sodium sodium-missing-message)))

  (define aead-key-bytes 32)
  (define nonce-bytes 24)
  (define tag-bytes 16)

  (define (random-bytes n)
    (need)
    (let ([bv (make-bytevector n 0)])
      ((foreign-procedure "randombytes_buf" (u8* size_t) void) bv n)
      bv))

  (define (check-key key)
    (unless (and (bytevector? key) (= (bytevector-length key) aead-key-bytes))
      (error 'sodium "the key must be 32 bytes")))

  ;; The nonce is a keyed BLAKE2b hash of ad and plaintext (a synthetic
  ;; nonce): the same input always gives the same token, so builds are
  ;; repeatable, and different inputs never share a nonce.
  ;; #t: a random nonce (tokens made while answering a request, whose input
  ;; a visitor may choose, so equal tokens mustn't confirm a guess)
  (define aead-random-nonce? (make-thread-parameter #f))

  (define (generichash out-len in key)
    (let ([out (make-bytevector out-len 0)])
      (unless (= 0 ((foreign-procedure "crypto_generichash" (u8* size_t u8* unsigned-long-long u8* size_t) int)
                    out out-len in (bytevector-length in) key (bytevector-length key)))
        (error 'sodium "hashing failed"))
      out))

  (define (synthetic-nonce key plain ad)
    (let* ([tag (string->utf8 "chezstro-nonce-v1")]
           [in (make-bytevector (+ (bytevector-length tag) 8 (bytevector-length ad) (bytevector-length plain)))]
           )
      (bytevector-copy! tag 0 in 0 (bytevector-length tag))
      ;; ad's length first, so (ad, plain) pairs can't run together
      (bytevector-u64-set! in (bytevector-length tag) (bytevector-length ad) (endianness big))
      (bytevector-copy! ad 0 in (+ (bytevector-length tag) 8) (bytevector-length ad))
      (bytevector-copy! plain 0 in (+ (bytevector-length tag) 8 (bytevector-length ad)) (bytevector-length plain))
      ;; its own subkey, not the encryption key itself
      (generichash nonce-bytes in (generichash 32 (string->utf8 "chezstro nonce key v1") key))))

  ;; -> nonce followed by ciphertext and tag. ad is authenticated, not
  ;; encrypted: a token made for one ad doesn't open with another.
  (define (aead-encrypt key plain ad)
    (need)
    (check-key key)
    (let* ([nonce (if (aead-random-nonce?) (random-bytes nonce-bytes) (synthetic-nonce key plain ad))]
           [out (make-bytevector (+ (bytevector-length plain) tag-bytes) 0)]
           [rc ((foreign-procedure "crypto_aead_xchacha20poly1305_ietf_encrypt"
                  (u8* uptr u8* unsigned-long-long u8* unsigned-long-long uptr u8* u8*) int)
                out 0 plain (bytevector-length plain) ad (bytevector-length ad) 0 nonce key)])
      (unless (= rc 0) (error 'sodium "encryption failed"))
      (let ([all (make-bytevector (+ nonce-bytes (bytevector-length out)))])
        (bytevector-copy! nonce 0 all 0 nonce-bytes)
        (bytevector-copy! out 0 all nonce-bytes (bytevector-length out))
        all)))

  ;; -> the plaintext, or #f when the token was changed, made with another
  ;; key or for another ad.
  (define (aead-decrypt key token ad)
    (need)
    (check-key key)
    (and (bytevector? token)
         (>= (bytevector-length token) (+ nonce-bytes tag-bytes))
         (let* ([nonce (make-bytevector nonce-bytes)]
                [clen (- (bytevector-length token) nonce-bytes)]
                [c (make-bytevector clen)]
                [out (make-bytevector (- clen tag-bytes) 0)])
           (bytevector-copy! token 0 nonce 0 nonce-bytes)
           (bytevector-copy! token nonce-bytes c 0 clen)
           (and (= 0 ((foreign-procedure "crypto_aead_xchacha20poly1305_ietf_decrypt"
                        (u8* uptr uptr u8* unsigned-long-long u8* unsigned-long-long u8* u8*) int)
                      out 0 0 c clen ad (bytevector-length ad) nonce key))
                out))))

  ;; ------------------------------------------------------------ base64url

  (define alphabet "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")

  ;; without padding
  (define (base64url-encode bv)
    (let ([n (bytevector-length bv)])
      (let-values ([(port get) (open-string-output-port)])
        (let loop ([i 0])
          (when (< i n)
            (let* ([b0 (bytevector-u8-ref bv i)]
                   [b1 (if (< (+ i 1) n) (bytevector-u8-ref bv (+ i 1)) 0)]
                   [b2 (if (< (+ i 2) n) (bytevector-u8-ref bv (+ i 2)) 0)]
                   [w (+ (* b0 65536) (* b1 256) b2)]
                   [chars (cond [(< (+ i 1) n) (if (< (+ i 2) n) 4 3)] [else 2])])
              (do ([k 0 (+ k 1)]) ((= k chars))
                (put-char port (string-ref alphabet (bitwise-and (bitwise-arithmetic-shift-right w (* 6 (- 3 k))) 63))))
              (loop (+ i 3)))))
        (get))))

  (define (char-value c)
    (cond [(char<=? #\A c #\Z) (- (char->integer c) 65)]
          [(char<=? #\a c #\z) (+ 26 (- (char->integer c) 97))]
          [(char<=? #\0 c #\9) (+ 52 (- (char->integer c) 48))]
          [(memv c '(#\- #\+)) 62]
          [(memv c '(#\_ #\/)) 63]
          [else #f]))

  ;; base64url or standard base64, padded or not -> bytevector, or #f
  (define (base64url-decode s)
    (and (string? s)
         (let* ([s (let loop ([s s]) (if (and (> (string-length s) 0) (char=? (string-ref s (- (string-length s) 1)) #\=))
                                         (loop (substring s 0 (- (string-length s) 1)))
                                         s))]
                [vals (map char-value (string->list s))]
                [n (length vals)])
           (and (for-all values vals)
                (not (= (mod n 4) 1))
                (let-values ([(port get) (open-bytevector-output-port)])
                  (let loop ([vs vals])
                    (cond
                      [(null? vs) (get)]
                      [else
                       (let* ([chunk (let take ([vs vs] [k 0]) (if (or (null? vs) (= k 4)) '() (cons (car vs) (take (cdr vs) (+ k 1)))))]
                              [len (length chunk)]
                              [w (fold-left (lambda (acc v) (+ (* acc 64) v)) 0 (append chunk (make-list (- 4 len) 0)))])
                         (do ([k 0 (+ k 1)]) ((= k (- len 1)))
                           (put-u8 port (bitwise-and (bitwise-arithmetic-shift-right w (* 8 (- 2 k))) 255)))
                         (loop (list-tail vs len)))])))))))
  )

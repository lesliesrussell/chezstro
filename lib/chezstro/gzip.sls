#!chezscheme
;; chezstro-pfu.7.3
;; gzip through the system zlib, when there is one. Every buffer zlib
;; touches lives outside the Scheme heap, so the call may run while other
;; threads collect.
(library (chezstro gzip)
  (export gzip-available? gzip-bytevector gunzip-size)
  (import (chezscheme))

  (define zlib?
    (exists (lambda (name) (guard (c [#t #f]) (load-shared-object name) #t))
            '("libz.dylib" "libz.so.1" "libz.so" "zlib1.dll")))

  (define-ftype z-stream
    (struct [next-in uptr] [avail-in unsigned-32] [total-in unsigned-long]
            [next-out uptr] [avail-out unsigned-32] [total-out unsigned-long]
            [msg uptr] [state uptr] [zalloc uptr] [zfree uptr] [opaque uptr]
            [data-type int] [adler unsigned-long] [reserved unsigned-long]))

  (define-syntax zproc
    (syntax-rules () [(_ e ...) (and zlib? (guard (c [#t #f]) (foreign-procedure e ...)))]))

  (define deflate-init2 (zproc "deflateInit2_" (uptr int int int int int string int) int))
  (define deflate (zproc __collect_safe "deflate" (uptr int) int))
  (define deflate-end (zproc "deflateEnd" (uptr) int))
  (define deflate-bound (zproc "deflateBound" (uptr unsigned-long) unsigned-long))
  (define zlib-version (zproc "zlibVersion" () string))
  ;; reached through zlib's handle, so they too exist only when zlib does
  (define copy-in (zproc "memcpy" (uptr u8* size_t) uptr))
  (define copy-out (zproc "memcpy" (u8* uptr size_t) uptr))
  (define zero! (zproc "memset" (uptr int size_t) uptr))

  (define (gzip-available?)
    (and deflate-init2 deflate deflate-end deflate-bound zlib-version copy-in copy-out zero! #t))

  ;; -> the gzip member for bv, or #f when there is no zlib or it failed
  ;; (zlib counts input in 32 bits: larger inputs aren't compressed)
  (define (gzip-bytevector bv)
    (guard (c [#t #f])
    (and (gzip-available?)
         (< (bytevector-length bv) #xFFFFFFFF)
         (let* ([n (bytevector-length bv)]
                [size (ftype-sizeof z-stream)]
                [addr #f] [strm #f] [in #f]
                [out #f]
                [ready? #f])
           (dynamic-wind
             void
             (lambda ()
               (set! addr (foreign-alloc size))
               (set! strm (make-ftype-pointer z-stream addr))
               (set! in (foreign-alloc (max n 1)))
               (zero! addr 0 size)
               ;; level 6, deflate, 15-bit window + 16 = gzip header, memLevel 8
               (and (= 0 (deflate-init2 addr 6 8 31 8 0 (zlib-version) size))
                    (begin
                      (set! ready? #t)
                      (let ([bound (deflate-bound addr n)])
                        (unless (< bound #xFFFFFFFF) (error 'gzip "input too large"))
                        (set! out (foreign-alloc bound))
                        (copy-in in bv n)
                        (ftype-set! z-stream (next-in) strm in)
                        (ftype-set! z-stream (avail-in) strm n)
                        (ftype-set! z-stream (next-out) strm out)
                        (ftype-set! z-stream (avail-out) strm bound)
                        (and (= 1 (deflate addr 4))   ; Z_FINISH -> Z_STREAM_END
                             (let* ([len (ftype-ref z-stream (total-out) strm)]
                                    [res (make-bytevector len)])
                               (copy-out res out len)
                               res))))))
             (lambda ()
               (when ready? (deflate-end addr))
               (when addr (foreign-free addr))
               (when in (foreign-free in))
               (when out (foreign-free out))))))))

  ;; The uncompressed size a gzip member records (mod 2^32), for tests.
  (define (gunzip-size gz)
    (let ([n (bytevector-length gz)])
      (and (>= n 18) (bytevector-u32-ref gz (- n 4) (endianness little))))))

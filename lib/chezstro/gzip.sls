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
  (define copy-in (foreign-procedure "memcpy" (uptr u8* size_t) uptr))
  (define copy-out (foreign-procedure "memcpy" (u8* uptr size_t) uptr))
  (define zero! (foreign-procedure "memset" (uptr int size_t) uptr))

  (define (gzip-available?)
    (and deflate-init2 deflate deflate-end deflate-bound zlib-version #t))

  ;; -> the gzip member for bv, or #f when there is no zlib or it failed
  (define (gzip-bytevector bv)
    (and (gzip-available?)
         (let* ([n (bytevector-length bv)]
                [size (ftype-sizeof z-stream)]
                [addr (foreign-alloc size)]
                [strm (make-ftype-pointer z-stream addr)]
                [in (foreign-alloc (max n 1))]
                [out #f]
                [ready? #f])
           (dynamic-wind
             void
             (lambda ()
               (zero! addr 0 size)
               ;; level 6, deflate, 15-bit window + 16 = gzip header, memLevel 8
               (and (= 0 (deflate-init2 addr 6 8 31 8 0 (zlib-version) size))
                    (begin
                      (set! ready? #t)
                      (let ([bound (deflate-bound addr n)])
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
               (foreign-free addr)
               (foreign-free in)
               (when out (foreign-free out)))))))

  ;; The uncompressed size a gzip member records (mod 2^32), for tests.
  (define (gunzip-size gz)
    (let ([n (bytevector-length gz)])
      (and (>= n 18) (bytevector-u32-ref gz (- n 4) (endianness little))))))

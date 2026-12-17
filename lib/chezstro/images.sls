#!chezscheme
;; chezstro-7n4
;; Image pipeline: the built-in Image and Picture components, image-url and
;; image-size.
;;
;; Sources live in src/assets/ ("hero.jpg" means src/assets/hero.jpg).
;; Dimensions are read from the file headers (PNG, JPEG, GIF, WebP, SVG) in
;; Scheme, so every <img> gets width/height and no layout shift. Variants
;; (resized, re-encoded) are produced by the first available tool:
;; ImageMagick (`magick`/`convert`), `cwebp` (WebP) or macOS `sips`
;; (JPEG/PNG/AVIF). They are cached in .chezstro-cache/images/ and emitted as
;; content-hashed files under dist/_assets/. With no suitable tool the
;; original is served unchanged. Set CHEZSTRO_IMAGE_TOOLS=none to force that.
;;
;; Paths starting with "/" refer to public/ and are never processed (but get
;; width/height when the file is readable); http(s) URLs pass through.
(library (chezstro images)
  (export image-dimensions image-url image-size register-image-components!
          reset-images! image-tools)
  (import (chezscheme) (chezstro util) (chezstro context) (chezstro components))

  ;; ------------------------------------------------------------ headers

  (define (u8 bv i) (bytevector-u8-ref bv i))
  (define (u16be bv i) (+ (* 256 (u8 bv i)) (u8 bv (+ i 1))))
  (define (u16le bv i) (+ (u8 bv i) (* 256 (u8 bv (+ i 1)))))
  (define (u24le bv i) (+ (u8 bv i) (* 256 (u8 bv (+ i 1))) (* 65536 (u8 bv (+ i 2)))))
  (define (u32be bv i) (+ (* 16777216 (u8 bv i)) (* 65536 (u8 bv (+ i 1))) (* 256 (u8 bv (+ i 2))) (u8 bv (+ i 3))))
  (define (ascii bv i n)
    (and (<= (+ i n) (bytevector-length bv))
         (list->string (map (lambda (k) (integer->char (u8 bv (+ i k)))) (iota n)))))

  ;; -> (list width height format-string) or #f. Zero-sized images count as
  ;; unreadable.
  (define (image-dimensions bv)
    (let ([d (raw-dimensions bv)])
      (and d (> (car d) 0) (> (cadr d) 0) (list (car d) (cadr d) (caddr d)))))

  ;; EXIF orientation of a JPEG (1 = upright), 1 for anything else.
  (define (image-orientation bv)
    (let ([d (guard (c [#t #f]) (and (>= (bytevector-length bv) 4) (= (u8 bv 0) #xFF) (= (u8 bv 1) #xD8)
                                     (jpeg-dimensions bv)))])
      (if (and d (= (length d) 4)) (cadddr d) 1)))

  (define (raw-dimensions bv)
    (let ([n (bytevector-length bv)])
      (guard (c [#t #f])
        (cond
          [(and (>= n 24) (equal? (ascii bv 1 3) "PNG"))
           (list (u32be bv 16) (u32be bv 20) "png")]
          [(and (>= n 10) (member (ascii bv 0 6) '("GIF87a" "GIF89a")))
           (list (u16le bv 6) (u16le bv 8) "gif")]
          [(and (>= n 4) (= (u8 bv 0) #xFF) (= (u8 bv 1) #xD8)) (jpeg-dimensions bv)]
          [(and (>= n 30) (equal? (ascii bv 0 4) "RIFF") (equal? (ascii bv 8 4) "WEBP"))
           (let ([chunk (ascii bv 12 4)])
             (cond
               [(equal? chunk "VP8 ") (list (logand (u16le bv 26) #x3FFF) (logand (u16le bv 28) #x3FFF) "webp")]
               [(equal? chunk "VP8L")
                (let ([b0 (u8 bv 21)] [b1 (u8 bv 22)] [b2 (u8 bv 23)] [b3 (u8 bv 24)])
                  (list (+ 1 (logior (ash (logand b1 #x3F) 8) b0))
                        (+ 1 (logior (ash (logand b3 #xF) 10) (ash b2 2) (ash (logand b1 #xC0) -6)))
                        "webp"))]
               [(equal? chunk "VP8X") (list (+ 1 (u24le bv 24)) (+ 1 (u24le bv 27)) "webp")]
               [else #f]))]
          [(svg-text? bv) (svg-dimensions (utf8->string bv))]
          [else #f]))))

  (define (jpeg-dimensions bv)
    (let ([n (bytevector-length bv)])
      (let loop ([i 2] [orientation 1])
        (cond
          [(>= (+ i 9) n) #f]
          [(not (= (u8 bv i) #xFF)) (loop (+ i 1) orientation)]
          [else
           (let ([m (u8 bv (+ i 1))])
             (cond
               [(memv m '(#xD8 #x01)) (loop (+ i 2) orientation)]
               [(and (>= m #xD0) (<= m #xD7)) (loop (+ i 2) orientation)]
               [(= m #xFF) (loop (+ i 1) orientation)]
               [(memv m '(#xC0 #xC1 #xC2 #xC3 #xC5 #xC6 #xC7 #xC9 #xCA #xCB #xCD #xCE #xCF))
                (let ([h (u16be bv (+ i 5))] [w (u16be bv (+ i 7))])
                  ;; EXIF orientations 5-8 rotate by 90 degrees
                  (if (memv orientation '(5 6 7 8)) (list h w "jpeg" orientation) (list w h "jpeg" orientation)))]
               [(= m #xE1)
                ;; a malformed Exif block only loses the orientation
                (loop (+ i 2 (u16be bv (+ i 2)))
                      (or (guard (c [#t #f]) (exif-orientation bv (+ i 4))) orientation))]
               [else (loop (+ i 2 (u16be bv (+ i 2))) orientation)]))]))))

  ;; Orientation tag from an APP1 Exif segment starting at i, or #f.
  (define (exif-orientation bv i)
    (and (equal? (ascii bv i 4) "Exif")
         (let* ([t (+ i 6)]
                [le? (equal? (ascii bv t 2) "II")]
                [r16 (lambda (k) (if le? (u16le bv k) (u16be bv k)))]
                [r32 (lambda (k) (if le? (+ (u16le bv k) (* 65536 (u16le bv (+ k 2)))) (u32be bv k)))]
                [ifd (+ t (r32 (+ t 4)))]
                [count (r16 ifd)])
           (let loop ([k 0])
             (and (< k count)
                  (let ([e (+ ifd 2 (* k 12))])
                    (if (= (r16 e) #x0112) (r16 (+ e 8)) (loop (+ k 1)))))))))

  (define (svg-text? bv)
    (let ([head (utf8->string (let ([b (make-bytevector (min 512 (bytevector-length bv)))])
                                (bytevector-copy! bv 0 b 0 (bytevector-length b)) b))])
      (and (string-contains head "<svg") #t)))

  ;; Value of attribute `name` in an opening tag: whitespace before the name,
  ;; optional spaces around `=`, single or double quotes.
  (define (svg-attr tag name)
    (let ([n (string-length tag)] [m (string-length name)])
      (let loop ([from 0])
        (let ([i (string-contains tag name from)])
          (and i
               (let* ([before-ok (and (> i 0) (char-whitespace? (string-ref tag (- i 1))))]
                      [j (let skip ([j (+ i m)]) (if (and (< j n) (char-whitespace? (string-ref tag j))) (skip (+ j 1)) j))]
                      [eq-ok (and (< j n) (char=? (string-ref tag j) #\=))]
                      [k (and eq-ok (let skip ([k (+ j 1)]) (if (and (< k n) (char-whitespace? (string-ref tag k))) (skip (+ k 1)) k)))]
                      [q (and k (< k n) (memv (string-ref tag k) '(#\" #\')) (string-ref tag k))])
                 (if (and before-ok q)
                     (let ([e (string-index-from tag q (+ k 1))])
                       (and e (substring tag (+ k 1) e)))
                     (loop (+ i 1)))))))))

  (define (svg-length v)
    (and v (let ([num (string->number (string-trim (if (string-suffix? "px" v) (substring v 0 (- (string-length v) 2)) v)))])
             (and num (> num 0) (exact (round num))))))

  (define (svg-dimensions text)
    (let* ([start (string-contains text "<svg")]
           [end (and start (string-index-from text #\> start))]
           [tag (and end (substring text start end))])
      (and tag
           (let ([w (svg-length (svg-attr tag "width"))]
                 [h (svg-length (svg-attr tag "height"))]
                 [vb (let ([v (svg-attr tag "viewBox")])
                       (and v (map string->number (filter (lambda (s) (not (string=? s ""))) (string-split (list->string (map (lambda (c) (if (or (char-whitespace? c) (char=? c #\,)) #\space c)) (string->list v))) #\space)))))])
             (cond
               [(and w h) (list w h "svg")]
               [(and vb (= (length vb) 4) (for-all number? vb))
                (list (exact (round (list-ref vb 2))) (exact (round (list-ref vb 3))) "svg")]
               [else #f])))))

  ;; ------------------------------------------------------------ tools

  (define (find-executable name)
    (let ([path (or (getenv "PATH") "")])
      (find (lambda (p) (file-exists? p))
            (map (lambda (d) (path-join d name)) (filter (lambda (d) (not (string=? d ""))) (string-split path #\:))))))

  (define tools-cache #f)

  ;; Alist of available tools: magick, convert, cwebp, sips.
  (define (image-tools)
    (or tools-cache
        (let ([t (if (equal? (getenv "CHEZSTRO_IMAGE_TOOLS") "none")
                     '()
                     (filter cdr (map (lambda (n) (cons (string->symbol n) (find-executable n)))
                                      '("magick" "convert" "cwebp" "sips"))))])
          (set! tools-cache t)
          t)))

  (define (sh-quote s) (string-append "'" (string-replace-all s "'" "'\\''") "'"))

  (define (run . parts)
    (= 0 (system (string-append (string-join parts " ") " >/dev/null 2>&1"))))

  (define (sips-format fmt) (cond [(member fmt '("jpeg" "jpg")) "jpeg"] [(string=? fmt "png") "png"] [(string=? fmt "avif") "avif"] [else #f]))

  ;; Produce `out` from `src` at width w in fmt. -> #t on success.
  (define (encode src src-fmt out w h fmt quality)
    (let ([tools (image-tools)])
      (or
        (let ([im (or (alist-ref tools 'magick) (alist-ref tools 'convert))])
          (and im (run (sh-quote im) (sh-quote src) "-auto-orient" "-resize" (format "~ax~a!" w h)
                       "-quality" (number->string quality) (sh-quote out))
               (valid-output? out fmt w)))
        (and (string=? fmt "webp") (alist-ref tools 'cwebp)
             (member src-fmt '("png" "jpeg" "webp"))
             (run (sh-quote (alist-ref tools 'cwebp)) "-quiet" "-q" (number->string quality)
                  "-resize" (number->string w) (number->string h) (sh-quote src) "-o" (sh-quote out))
             (valid-output? out fmt w))
        (and (sips-format fmt) (alist-ref tools 'sips)
             (member src-fmt '("png" "jpeg" "gif" "webp"))
             (run (sh-quote (alist-ref tools 'sips)) "-s" "format" (sips-format fmt)
                  "-s" "formatOptions" (number->string quality)
                  "-z" (number->string h) (number->string w)
                  (sh-quote src) "--out" (sh-quote out))
             (valid-output? out fmt w)))))

  (define (can-encode? fmt src-fmt)
    (let ([tools (image-tools)])
      (or (alist-ref tools 'magick) (alist-ref tools 'convert)
          (and (string=? fmt "webp") (alist-ref tools 'cwebp) (member src-fmt '("png" "jpeg" "webp")) #t)
          (and (sips-format fmt) (alist-ref tools 'sips) (member src-fmt '("png" "jpeg" "gif" "webp")) #t))))

  ;; ------------------------------------------------------------ assets

  (define (fnv64 bv)
    (let loop ([i 0] [h #xcbf29ce484222325])
      (if (= i (bytevector-length bv))
          h
          (loop (+ i 1) (logand (* (logxor h (bytevector-u8-ref bv i)) #x100000001b3) #xFFFFFFFFFFFFFFFF)))))

  (define (short-hash bv)
    (let ([s (number->string (fnv64 bv) 36)])
      (string-downcase (substring s 0 (min 8 (string-length s))))))

  ;; Per-build memo: source path -> info; output name -> url
  (define sources (make-hashtable string-hash string=?))
  (define emitted (make-hashtable string-hash string=?))
  (define warned (make-hashtable string-hash string=?))
  (define memo-lock (make-mutex))   ; chezstro-pfu.7.1: on-demand pages use these from many threads

  (define (reset-images!)
    (with-mutex memo-lock
      (hashtable-clear! sources)
      (hashtable-clear! emitted)
      (hashtable-clear! warned)))

  (define-record-type source (fields path rel width height format hash orientation))

  (define (fail fmt . args)
    (raise (condition (make-error) (make-who-condition 'image) (make-message-condition (apply format fmt args)))))

  (define (load-source rel)
    (let ([rel (if (string-prefix? "./" rel) (substring rel 2 (string-length rel)) rel)])
      (or (with-mutex memo-lock (hashtable-ref sources rel #f))   ; chezstro-pfu.7.1
          (let ([path (src-path "assets" rel)])
            (when (exists (lambda (s) (string=? s "..")) (path-split-segments rel))
              (fail "image path ~s may not contain .." rel))
            (unless (file-regular? path)
              (fail "image not found: src/assets/~a" rel))
            (let* ([bv (read-file-bytes path)]
                   [dims (image-dimensions bv)])
              (unless dims (fail "src/assets/~a: unrecognized image format (png, jpeg, gif, webp and svg are supported)" rel))
              (let ([s (make-source path rel (car dims) (cadr dims) (caddr dims) (short-hash bv) (image-orientation bv))])
                (with-mutex memo-lock (hashtable-set! sources rel s))
                s))))))

  ;; File-name stem safe for URLs and srcset: [A-Za-z0-9_-], others -> "-".
  (define (safe-stem s)
    (let ([t (list->string (map (lambda (c) (if (or (char-alphabetic? c) (char-numeric? c) (memv c '(#\_ #\-))) (if (< (char->integer c) 128) c #\-) #\-))
                                (string->list s)))])
      (if (string=? t "") "image" t)))

  (define (ext-of fmt) (if (string=? fmt "jpeg") "jpg" fmt))

  (define (warn-once key fmt . args)
    ;; chezstro-pfu.7.1
    (when (with-mutex memo-lock
            (and (not (hashtable-ref warned key #f)) (begin (hashtable-set! warned key #t) #t)))
      (log-line (current-error-port) "  warning: ~a\n" (apply format fmt args))))

  (define (asset-url name) (path-join (config-ref 'base "/") "_assets" name))

  (define (emit-file! name from)
    (with-mutex memo-lock   ; chezstro-pfu.7.1: one copy, even from two threads
      (unless (hashtable-ref emitted name #f)
        (let ([out (current-out-dir)])
          (when out (copy-file from (path-join out "_assets" name))))
        (hashtable-set! emitted name #t)))
    (asset-url name))

  (define (normalize-format f src-fmt)
    (let* ([f (cond [(not f) src-fmt] [(symbol? f) (symbol->string f)] [else (string-downcase f)])]
           [f (if (string=? f "jpg") "jpeg" f)])
      (unless (member f known-formats)
        (fail "unknown image format ~s (use webp, avif, png, jpeg or gif)" f))
      f))

  ;; -> (values url width height format) for one variant.
  (define (variant src want-w fmt quality)
    (let* ([w0 (source-width src)] [h0 (source-height src)]
           [w (max 1 (min (exact (round want-w)) w0))]
           [h (max 1 (exact (round (/ (* w h0) w0))))]
           [stem (safe-stem (path-root (path-last (source-rel src))))]
           [original (lambda ()
                       (values (emit-file! (string-append stem "." (source-hash src) "." (ext-of (source-format src)))
                                           (source-path src))
                               w0 h0 (source-format src)))])
      (cond
        ;; vectors and animations are served as they are
        [(member (source-format src) '("svg" "gif")) (original)]
        [(and (= w w0) (string=? fmt (source-format src))) (original)]
        ;; cwebp and sips keep pixels unrotated and drop the EXIF tag, which
        ;; would distort rotated photos; browsers honor EXIF on the original
        [(rotation-blocked? src)
         (warn-once (string-append "rot:" (source-rel src))
                    "src/assets/~a has EXIF rotation; install ImageMagick to resize it (serving the original)" (source-rel src))
         (original)]
        [(not (can-encode? fmt (source-format src)))
         (warn-once fmt "no installed tool can write ~a images (install ImageMagick; cwebp and macOS sips also work); serving originals" fmt)
         (original)]
        [else
         (let* ([name (format "~a.~a.~aw.~a" stem (source-hash src)
                              (string-append (number->string w) (if (= quality 80) "" (format "q~a" quality)))
                              (ext-of fmt))]
                [cache-dir (path-join (current-root) ".chezstro-cache" "images")]
                [cached (path-join cache-dir name)])
           (if (or (valid-output? cached fmt w)
                   (begin (mkdir-p cache-dir)
                          ;; temp name keeps the real extension: ImageMagick picks
                          ;; the output format from it
                          ;; chezstro-pfu.7.1: unique, since another thread may encode the same variant
                          (let ([tmp (path-join cache-dir (string-append ".tmp-" (unique-suffix) "-" name))])
                            (if (encode (source-path src) (source-format src) tmp w h fmt quality)
                                (begin (rename-file tmp cached) #t)
                                (begin (when (file-exists? tmp) (delete-file tmp)) #f)))))
               (values (emit-file! name cached) w h fmt)
               (begin
                 (warn-once (string-append "fail:" name) "could not convert src/assets/~a to ~a; serving the original" (source-rel src) fmt)
                 (original))))])))

  ;; A cache entry is used only if it parses as the expected format (AVIF,
  ;; which we cannot parse, needs an ISO-BMFF `ftyp` box).
  ;; ... and, where we can parse it, has the requested width.
  (define (valid-output? path fmt w)
    (and (file-regular? path)
         (let ([bv (read-file-bytes path)])
           (if (string=? fmt "avif")
               (and (> (bytevector-length bv) 12) (equal? (ascii bv 4 4) "ftyp"))
               (let ([d (image-dimensions bv)]) (and d (string=? (caddr d) fmt) (= (car d) w)))))))

  ;; EXIF-rotated JPEGs can only be re-encoded by ImageMagick.
  (define (rotation-blocked? src)
    (and (not (= (source-orientation src) 1))
         (not (or (alist-ref (image-tools) 'magick) (alist-ref (image-tools) 'convert)))))

  (define known-formats '("webp" "avif" "png" "jpeg" "gif" "svg"))

  (define (default-format src-fmt)
    (let ([tools (image-tools)])
      (cond
        [(member src-fmt '("svg" "gif")) src-fmt]
        [(or (alist-ref tools 'magick) (alist-ref tools 'convert)
             (and (alist-ref tools 'cwebp) (member src-fmt '("png" "jpeg" "webp"))))
         "webp"]
        [else src-fmt])))

  ;; URL of a processed image: (image-url "hero.jpg" [width] [format]).
  (define image-url
    (case-lambda
      [(rel) (image-url rel #f #f)]
      [(rel width) (image-url rel width #f)]
      [(rel width fmt)
       (let ([src (load-source rel)])
         (let-values ([(url w h f) (variant src (or width (source-width src))
                                            (normalize-format fmt (source-format src)) 80)])
           url))]))

  ;; Intrinsic size: (image-size "hero.jpg") -> (width . height)
  (define (image-size rel)
    (let ([src (load-source rel)]) (cons (source-width src) (source-height src))))

  ;; ------------------------------------------------------------ components

  (define image-own-props '(src alt width height widths sizes format formats quality))

  (define (passthrough-attrs props)
    (map (lambda (p) (list (car p) (cdr p)))
         (filter (lambda (p) (not (memq (car p) image-own-props))) props)))

  (define (prop props k) (let ([p (assq k props)]) (and p (cdr p))))

  ;; lazy/async unless the caller set them (their attrs pass through)
  (define (img-defaults props)
    (append (if (assq 'loading props) '() '((loading "lazy")))
            (if (assq 'decoding props) '() '((decoding "async")))
            (if (current-dev?) '((data-image-component "")) '())))   ; chezstro-wy2: the toolbar's audit knows it

  (define (require-alt props)
    (let ([alt (prop props 'alt)])
      (unless (string? alt)
        (fail "Image ~s needs an alt attribute (use \"\" for decorative images)" (prop props 'src)))
      alt))

  (define (to-number v) (cond [(number? v) v] [(string? v) (string->number v)] [else #f]))

  ;; Pass-through for public/ paths and remote URLs: add known dimensions.
  (define (unprocessed-img props alt)
    (let* ([src (prop props 'src)]
           [dims (and (string-prefix? "/" src)
                      (let ([f (path-join (current-root) "public" src)])
                        (and (file-regular? f)
                             (not (exists (lambda (s) (string=? s "..")) (path-split-segments src)))
                             (image-dimensions (read-file-bytes f)))))]
           [w (or (to-number (prop props 'width)) (and dims (car dims)))]
           [h (or (to-number (prop props 'height))
                  (and dims w (exact (round (/ (* w (cadr dims)) (car dims))))))])
      `(img (@ (src ,(if (string-prefix? "/" src) (path-join (config-ref 'base "/") src) src))
               (alt ,alt)
               ,@(if w `((width ,w)) '()) ,@(if h `((height ,h)) '())
               ,@(img-defaults props)
               ,@(passthrough-attrs props)))))

  (define (remote-or-public? src)
    (or (string-prefix? "/" src) (string-prefix? "http://" src) (string-prefix? "https://" src)
        (string-prefix? "data:" src)))

  ;; -> (values src-url srcset-or-#f width height format)
  (define (srcset-for src props fmt)
    (let* ([quality (or (to-number (prop props 'quality)) 80)]
           [display-w (min (source-width src)
                           (or (to-number (prop props 'width))
                               (let ([h (to-number (prop props 'height))])
                                 (and h (/ (* h (source-width src)) (source-height src))))
                               (source-width src)))]
           [widths (let ([ws (prop props 'widths)])
                     (and (list? ws) (pair? ws)
                          (list-sort < (filter (lambda (x) (and x (<= x (source-width src)))) (map to-number ws)))))])
      (let-values ([(url vw vh f) (variant src display-w fmt quality)])
        ;; width/height describe the display box even when a fallback serves
        ;; a larger original, so layout does not depend on installed tools
        (define w (exact (round display-w)))
        (define h (max 1 (exact (round (/ (* w (source-height src)) (source-width src))))))
        (if (and widths (pair? widths) (not (member (source-format src) '("svg" "gif"))))
            (let ([entries (map (lambda (ww)
                                  (let-values ([(u vw vh vf) (variant src ww fmt quality)])
                                    (format "~a ~aw" u vw)))
                                widths)])
              (values url (string-join (delete-dups entries) ", ") w h f))
            (values url #f w h f)))))

  (define (delete-dups l)
    (let loop ([l l] [acc '()])
      (cond [(null? l) (reverse acc)] [(member (car l) acc) (loop (cdr l) acc)] [else (loop (cdr l) (cons (car l) acc))])))

  (define (default-sizes props w)
    (or (prop props 'sizes) (format "(min-width: ~apx) ~apx, 100vw" w w)))

  (define (Image props children)
    (let* ([alt (require-alt props)]
           [srcrel (prop props 'src)])
      (unless (string? srcrel) (fail "Image needs a src"))
      (if (remote-or-public? srcrel)
          (unprocessed-img props alt)
          (let* ([src (load-source srcrel)]
                 [fmt (normalize-format (prop props 'format) (default-format (source-format src)))])
            (let-values ([(url srcset w h f) (srcset-for src props fmt)])
              `(img (@ (src ,url)
                       ,@(if srcset `((srcset ,srcset) (sizes ,(default-sizes props w))) '())
                       (alt ,alt) (width ,w) (height ,h)
                       ,@(img-defaults props)
                       ,@(passthrough-attrs props))))))))

  (define mime '(("avif" . "image/avif") ("webp" . "image/webp") ("jpeg" . "image/jpeg")
                 ("png" . "image/png") ("gif" . "image/gif") ("svg" . "image/svg+xml")))

  ;; <picture> with a <source> per modern format and an <img> fallback in the
  ;; original format. (formats ("avif" "webp")) by default; formats no tool
  ;; can write are skipped.
  (define (Picture props children)
    (let* ([alt (require-alt props)]
           [srcrel (prop props 'src)])
      (unless (string? srcrel) (fail "Picture needs a src"))
      (if (remote-or-public? srcrel)
          (unprocessed-img props alt)
          (let* ([src (load-source srcrel)]
                 [fallback (if (string=? (source-format src) "webp") "png" (source-format src))]
                 [formats (map (lambda (f) (normalize-format f fallback))
                               (or (prop props 'formats) '("avif" "webp")))]
                 [formats (filter (lambda (f) (and (not (string=? f fallback))
                                                   (not (member (source-format src) '("svg" "gif")))
                                                   (can-encode? f (source-format src))
                                                   (not (rotation-blocked? src))))
                                  formats)])
            (let-values ([(url srcset w h f) (srcset-for src props fallback)])
              `(picture
                 ,@(map (lambda (fmt)
                          (let-values ([(u ss sw sh sf) (srcset-for src props fmt)])
                            `(source (@ (type ,(alist-ref mime sf "image/*"))
                                        (srcset ,(or ss u))
                                        ,@(if ss `((sizes ,(default-sizes props w))) '())))))
                        formats)
                 (img (@ (src ,url)
                         ,@(if srcset `((srcset ,srcset) (sizes ,(default-sizes props w))) '())
                         (alt ,alt) (width ,w) (height ,h)
                         ,@(img-defaults props)
                         ,@(passthrough-attrs props)))))))))

  (define (register-image-components!)
    (register-component! 'Image Image)
    (register-component! 'Picture Picture))
  )

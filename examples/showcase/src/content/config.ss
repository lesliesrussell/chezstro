;; chezstro-i45
;; Every collection the festival reads, checked at build time.

;; Markdown files in src/content/artists/
(define-collection artists
  (name string)
  (genre string)
  (origin string)
  (day string)
  (stage (reference stages))
  (image string)
  (headliner boolean #f)
  (tags (list string) '())
  (draft boolean #f))

;; one JSON file holding every stage
(define-collection stages
  (loader (file "data/stages.json"))
  (name string)
  (capacity integer)
  (vibe string))

;; one Scheme datum holding the timetable
(define-collection sets
  (loader (file "data/sets.ss"))
  (artist (reference artists))
  (stage (reference stages))
  (day string)
  (start string)
  (end string))

;; a JSON file per crew member, found by a glob pattern
(define-collection crew
  (loader (glob "data/crew/*.json"))
  (name string)
  (role string))

;; news: .md, .mdx and .mdoc entries side by side
(define-collection news
  (title string)
  (date date)
  (summary string)
  (author (reference crew))
  (tags (list string) '())
  (draft boolean #f))

;; a procedure, its answer cached for an hour in .chezstro-cache/content/
(define-collection forecast
  (loader (lambda ()
            (map (lambda (day temp sky)
                   `((id . ,day) (day . ,day) (high . ,temp) (sky . ,sky)))
                 '("friday" "saturday" "sunday")
                 '(27 31 24)
                 '("sun, then more sun" "hot, loud, cloudless" "a thunderstorm of applause")))
          (max-age . 3600))
  (day string)
  (high integer)
  (sky string))

;; live: asked again on every request, in pages rendered on demand. The
;; festival clock turns every four minutes, so each refresh can bring a new
;; act to each stage.
(define-collection now-playing
  (loader (live-loader
            (lambda (stage)
              (let* ([sets (get-collection "sets")]
                     [tick (quotient (time-second (current-time)) 240)]
                     [stages '("main" "tent" "dome")])
                (filter (lambda (r) (or (not stage) (string=? (alist-ref r 'id) stage)))
                        (map (lambda (s i)
                               (let* ([here (filter (lambda (e) (string=? (reference-id (entry-ref e 'stage)) s)) sets)]
                                      [e (list-ref here (modulo (+ tick i) (length here)))])
                                 `((id . ,s)
                                   (stage . ,s)
                                   (artist . ,(reference-id (entry-ref e 'artist)))
                                   (energy . ,(+ 40 (modulo (* (+ tick 7) (+ i 3) 37) 60))))))
                             stages '(0 1 2)))))))
  (stage string)
  (artist (reference artists))
  (energy integer))

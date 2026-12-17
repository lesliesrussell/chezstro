;; chezstro-i45
;; One act: art, name, genre. The art and the name carry transition names,
;; so they morph into the artist's own page.
(define-component (ArtistCard entry [size "md"])
  (let ([slug (entry-slug entry)])
    `(a (@ (href ,(href (string-append "/lineup/" slug "/"))) (class "artist card"))
        (Image (@ (src ,(entry-ref entry 'image)) (alt "") (width 600) (widths (300 600)) (sizes "(min-width: 768px) 25vw, 50vw")
                  (transition-name ,(string-append "art-" slug))))
        (div (@ (class "p-4"))
          ,(if (entry-ref entry 'headliner) '(span (@ (class "chip")) "Headliner") '())
          (h3 (@ (class "display mt-2 text-3xl") (transition-name ,(string-append "name-" slug))) ,(entry-ref entry 'name))
          (p (@ (class "mt-1 text-sm text-white/65")) ,(entry-ref entry 'genre) " · " ,(entry-ref entry 'origin)))
        (style "
          .artist { display: block; overflow: hidden; text-decoration: none; transition: transform .25s, border-color .25s; }
          .artist img { width: 100%; height: auto; aspect-ratio: 1; object-fit: cover; transition: transform .5s; }
          .artist:hover { transform: rotate(-1deg) translateY(-4px); border-color: var(--color-hot); }
          .artist:hover img { transform: scale(1.06); }
        "))))

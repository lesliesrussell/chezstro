;; chezstro-jvb
(define posts
  (sort-by 'date (get-collection "blog" (lambda (e) (not (entry-ref e 'draft)))) string>?))

`(Base (@ (title "Home"))
   (section (@ (class "hero"))
     (h1 "Static sites, " (em "in Scheme."))
     (p "chezstro renders pages written as S-expressions to plain HTML. "
        "The counter below is an island: the only JavaScript on this page."))
   ;; chezstro-7n4: resized to 480/800/1200 px, AVIF + WebP + JPEG fallback
   (Picture (@ (src "dusk.jpg") (alt "Dusk over rolling hills") (width 800) (widths (480 800 1200))
               (loading "eager") (class "hero-img")))
   (island (@ (component "Counter") (client "visible") (props ((start . 3) (label . "Islands hydrated")))))
   (h2 "Latest posts")
   (ul (@ (class "post-list"))
     ,@(map (lambda (p) `(PostCard (@ (post ,p)))) (take posts 5))))
